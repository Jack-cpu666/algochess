/* VDO.Ninja is used solely for video transport. Ember retains its own search. */
let vdoReceiver = null;
let vdoCandidates = [];
let vdoConnectionVersion = 0;
let vdoConnectionTimeout = null;
let vdoRetryInterval = null;
let vdoAttached = false;
let vdoSdkPromise = null;

function parseVdoLink(input) {
 let text = String(input || '').trim();
 if (!text) throw Error('Paste the viewer link or Stream ID from VDO.Ninja.');

 // Extract embedded VDO.Ninja URL if pasted from iOS Share Sheet / message text.
 const urlMatch = text.match(/https?:\/\/[^\s"'<>]+/i) || text.match(/(?:[a-z0-9-]+\.)*vdo\.ninja\/[^\s"'<>]*/i);
 if (urlMatch) text = urlMatch[0].replace(/[),.;]+$/, '');

 // Direct Stream ID (without URL).
 if (/^[A-Za-z0-9_-]{3,128}$/.test(text)) {
  return { streamID: text };
 }

 if (/^(?:[a-z0-9-]+\.)*vdo\.ninja(?:\/|\?|$)/i.test(text)) {
  text = 'https://' + text;
 }

 let url;
 try {
  url = new URL(text);
 } catch {
  throw Error('Use a VDO.Ninja viewer link (https://vdo.ninja/?view=…) or Stream ID.');
 }

 const host = url.hostname.toLowerCase();
 if (!['https:', 'http:'].includes(url.protocol) || (host !== 'vdo.ninja' && !host.endsWith('.vdo.ninja')) || url.username || url.password) {
  throw Error('Use a viewer link from vdo.ninja.');
 }

 // Merge query params and hash fragment params (e.g. #p=secret) case-insensitively.
 const params = new Map();
 const collectParams = raw => {
  if (!raw) return;
  const sp = new URLSearchParams(raw);
  for (const [k, v] of sp.entries()) {
   const key = k.toLowerCase();
   if (!params.has(key) || v !== '') params.set(key, v);
  }
 };
 collectParams(url.search.slice(1));
 if (url.hash && url.hash.includes('=')) {
  collectParams(url.hash.slice(1));
 }

 if (params.has('whep') || params.has('whip')) {
  throw Error('Use the normal VDO.Ninja viewer link with WHIP mode turned OFF in the app.');
 }

 for (const key of ['wss', 'wss2']) {
  if (params.has(key)) {
   const val = (params.get(key) || '').trim().toLowerCase().replace(/^wss?:\/\//, '').replace(/\/+$/, '');
   if (val && val !== 'wss.vdo.ninja') {
    throw Error('Use the default VDO.Ninja signaling server (wss.vdo.ninja).');
   }
  }
 }

 const fromPush = !params.get('view') && !params.get('v') && !params.get('pull') && !!params.get('push');
 const rawStream = params.get('view') || params.get('v') || params.get('pull') || params.get('push') || '';
 const streamID = rawStream.split(',')[0].trim();
 if (!streamID || !/^[A-Za-z0-9_-]{1,128}$/.test(streamID)) {
  throw Error('The viewer link needs a valid view Stream ID (e.g. ?view=YourID).');
 }

 const result = { streamID };
 if (fromPush) result.fromPush = true;

 const passKey = ['password', 'pass', 'p'].find(k => params.has(k));
 if (passKey !== undefined) {
  const pw = params.get(passKey);
  if (pw.toLowerCase() === 'false' || pw === '0') {
   result.password = false;
  } else if (pw !== '') {
   result.password = pw;
  }
 }

 const room = (params.get('room') || params.get('r') || '').trim();
 if (room) result.room = room;

 const salt = (params.get('salt') || '').trim();
 if (salt) result.salt = salt;

 if (params.has('hash') && !('password' in result)) {
  result.hasHashParam = true;
 }

 return result;
}

function loadVdoSDK() {
 if (window.VDONinjaSDK) return Promise.resolve();
 if (vdoSdkPromise) return vdoSdkPromise;
 vdoSdkPromise = new Promise((resolve, reject) => {
  const s = document.createElement('script');
  s.src = '/vendor/vdoninja-sdk-1.6.2.min.js';
  s.onload = () => {
   if (window.VDONinjaSDK) resolve();
   else {
    vdoSdkPromise = null;
    reject(Error('VDO.Ninja SDK loaded unexpectedly without VDONinjaSDK.'));
   }
  };
  s.onerror = () => {
   s.remove();
   vdoSdkPromise = null;
   reject(Error('Could not load the video receiver script (/vendor/vdoninja-sdk-1.6.2.min.js). Reload and try again.'));
  };
  document.head.append(s);
 });
 return vdoSdkPromise;
}

function clearVdoTimers() {
 if (vdoConnectionTimeout) {
  clearTimeout(vdoConnectionTimeout);
  vdoConnectionTimeout = null;
 }
 if (vdoRetryInterval) {
  clearInterval(vdoRetryInterval);
  vdoRetryInterval = null;
 }
}

function disconnectOtherVdo(winner) {
 const others = vdoCandidates.filter(s => s && s !== winner);
 vdoCandidates = winner ? [winner] : [];
 vdoReceiver = winner || null;
 for (const s of others) {
  try { s.disconnect().catch(() => {}); } catch {}
 }
}

function disconnectVdo(statusText) {
 ++vdoConnectionVersion;
 clearVdoTimers();
 const all = new Set(vdoCandidates);
 if (vdoReceiver) all.add(vdoReceiver);
 vdoCandidates = [];
 vdoReceiver = null;
 vdoAttached = false;
 for (const s of all) {
  try { s.disconnect().catch(() => {}); } catch {}
 }
 if (typeof $ === 'function' && $('connectVdo')) {
  $('connectVdo').disabled = false;
  if (typeof statusText === 'string' && $('vdoStatus')) {
   $('vdoStatus').textContent = statusText;
  }
 }
}

async function attachVdoTrack(track, version) {
 if (version !== vdoConnectionVersion || track.kind !== 'video') return;
 clearVdoTimers();
 const wasAttached = vdoAttached;
 vdoAttached = true;

 const oldStream = stream;
 const nextStream = new MediaStream([track]);
 stream = nextStream;
 captureSourceKind = 'VDO.Ninja native broadcast';
 video.muted = true;
 video.playsInline = true;
 video.srcObject = nextStream;
 if (oldStream && oldStream !== nextStream) {
  oldStream.getTracks().forEach(t => { if (t !== track) { try { t.stop(); } catch {} } });
 }

 track.onended = () => {
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  captureEvent('native track ended');
  vdoAttached = false;
  // Let VDONinjaSDK retry / escalate to TURN relay instead of tearing down the whole session.
  $('vdoStatus').textContent = 'Video track dropped. Reconnecting via relay…';
 };
 track.onmute = () => {
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  captureEvent('native feed muted');
  $('vdoStatus').textContent = 'Native screen feed paused. Waiting for frames…';
 };
 track.onunmute = () => {
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  captureEvent('native feed resumed');
  video.play().catch(() => {});
  $('vdoStatus').textContent = 'Native screen feed resumed.';
 };

 $('vdoStatus').textContent = 'Video track connected. Waiting for first frame…';
 $('stop').disabled = false;
 $('crop').disabled = false;
 $('auto').disabled = false;
 $('connectVdo').disabled = false;

 try {
  await video.play();
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  const ready = await waitForVideoReady(video, 10000, () => version !== vdoConnectionVersion || stream !== nextStream);
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  lastCaptureFrameAt = Date.now();
  if (typeof startCaptureWorker === 'function') startCaptureWorker(track);
  if (typeof drawPopup === 'function') drawPopup();
  if (!ready) {
   $('vdoStatus').textContent = 'Stream connected, still waiting for first decoded frame. Keep VDO.Ninja SCREEN broadcast active.';
   return;
  }
  $('vdoStatus').textContent = 'Native screen feed connected (' + video.videoWidth + '×' + video.videoHeight + '). Select and accept the board, then press Track moves.';
  if (!wasAttached || !area) {
   openBoardPicker({ autoRun: true });
  } else {
   drawLivePreview();
   if (typeof drawPopup === 'function') drawPopup();
  }
 } catch (e) {
  if (version !== vdoConnectionVersion || stream !== nextStream) return;
  $('vdoStatus').textContent = 'Video arrived. Tap Play on the source video below, then Adjust board crop.';
  const onFirstPlay = async () => {
   if (version !== vdoConnectionVersion || stream !== nextStream) return;
   const ready = await waitForVideoReady(video, 8000, () => version !== vdoConnectionVersion || stream !== nextStream);
   if (ready && version === vdoConnectionVersion && stream === nextStream) {
    lastCaptureFrameAt = Date.now();
    if (typeof startCaptureWorker === 'function') startCaptureWorker(track);
    if (!area) openBoardPicker({ autoRun: true });
   }
  };
  video.addEventListener('playing', onFirstPlay, { once: true });
 }
}

if (typeof document !== 'undefined' && typeof $ === 'function' && $('connectVdo')) {
 $('vdoLink').addEventListener('keydown', e => {
  if (e.key === 'Enter') $('connectVdo').click();
 });

 $('connectVdo').onclick = async () => {
  let settings;
  try {
   settings = parseVdoLink($('vdoLink').value);
  } catch (e) {
   $('vdoStatus').textContent = e.message;
   return;
  }

  const hasSubtleCrypto = !!(window.crypto && window.crypto.subtle);
  if ('password' in settings && settings.password !== false && !hasSubtleCrypto) {
   $('vdoStatus').textContent = 'Password-protected VDO.Ninja links require a secure origin (HTTPS, localhost, or 127.0.0.1).';
   return;
  }

  stop();
  const version = ++vdoConnectionVersion;
  $('connectVdo').disabled = true;
  $('vdoStatus').textContent = settings.fromPush
   ? 'Connecting to broadcast (using Stream ID from push link)…'
   : 'Connecting to VDO.Ninja signaling…';

  try {
   await loadVdoSDK();
   if (version !== vdoConnectionVersion) return;

   // When no password is in the URL, try BOTH open (password: false, unhashed streamID)
   // and default-key signaling in parallel so any open VDO.Ninja app/web broadcast connects immediately.
   const modes = 'password' in settings
    ? [{ label: settings.password === false ? 'open' : 'password', password: settings.password }]
    : hasSubtleCrypto
     ? [{ label: 'open', password: false }, { label: 'default', password: undefined }]
     : [{ label: 'open', password: false }];

   const viewOpts = { audio: false, video: true, downloads: false, allowresources: false };
   const requesters = [];
   let winner = null;

   const startMode = async mode => {
    const sdkOptions = {
     salt: settings.salt || 'vdo.ninja',
     host: 'wss://wss.vdo.ninja',
     debug: false
    };
    if (mode.password !== undefined) sdkOptions.password = mode.password;

    const sdk = new VDONinjaSDK(sdkOptions);
    vdoCandidates.push(sdk);
    if (!vdoReceiver) vdoReceiver = sdk;

    let lastRequestAt = 0;
    const requestStream = (force = false) => {
     if (version !== vdoConnectionVersion || vdoAttached) return;
     if (winner && winner !== sdk) return;
     if (!force && sdk.connections && sdk.connections.size > 0) return;
     const now = Date.now();
     if (!force && now - lastRequestAt < 4000) return;
     lastRequestAt = now;
     sdk.view(settings.streamID, viewOpts).catch(err => {
      if (version === vdoConnectionVersion) captureEvent('vdo(' + mode.label + ') view err ' + (err?.message || ''));
     });
    };
    requesters.push(requestStream);

    sdk.addEventListener('track', e => {
     if (version !== vdoConnectionVersion) return;
     if (!e.detail?.track) return;
     if (!winner) {
      winner = sdk;
      disconnectOtherVdo(sdk);
      captureEvent('vdo matched mode=' + mode.label);
     }
     if (winner === sdk) attachVdoTrack(e.detail.track, version);
    });
    sdk.addEventListener('peerConnected', () => {
     if (version !== vdoConnectionVersion) return;
     if (!winner) {
      winner = sdk;
      disconnectOtherVdo(sdk);
      captureEvent('vdo peerConnected mode=' + mode.label);
     }
     if (winner === sdk && !vdoAttached) {
      $('vdoStatus').textContent = 'Peer connected. Waiting for video track…';
     }
    });
    sdk.addEventListener('streamAdded', () => requestStream(true));
    sdk.addEventListener('videoaddedtoroom', () => requestStream(true));
    sdk.addEventListener('relayEscalated', () => {
     if (version === vdoConnectionVersion && (!winner || winner === sdk)) {
      captureEvent('vdo(' + mode.label + ') relayEscalated');
      if (!vdoAttached) $('vdoStatus').textContent = 'Switching to TURN relay for 5G/NAT…';
     }
    });
    sdk.addEventListener('connectionRecovering', () => {
     if (version === vdoConnectionVersion && (!winner || winner === sdk)) {
      captureEvent('vdo(' + mode.label + ') recovering');
     }
    });
    sdk.addEventListener('connectionFailed', e => {
     if (version === vdoConnectionVersion && (!winner || winner === sdk)) {
      captureEvent('vdo(' + mode.label + ') connectionFailed ' + (e.detail?.reason || ''));
      $('vdoStatus').textContent = 'WebRTC connection failed (' + (e.detail?.reason || 'ICE/NAT') + '). Retrying…';
     }
    });
    sdk.addEventListener('reconnecting', () => {
     if (version === vdoConnectionVersion && (!winner || winner === sdk)) {
      $('vdoStatus').textContent = 'Reconnecting to native video…';
     }
    });
    sdk.addEventListener('reconnected', () => {
     if (version === vdoConnectionVersion && (!winner || winner === sdk) && !vdoAttached) {
      $('vdoStatus').textContent = 'Signaling reconnected. Waiting for video…';
      requestStream(true);
     }
    });
    sdk.addEventListener('error', e => {
     if (version === vdoConnectionVersion) {
      captureEvent('vdo(' + mode.label + ') error ' + (e.detail?.error || ''));
     }
    });
    sdk.addEventListener('alert', e => {
     if (version === vdoConnectionVersion) {
      captureEvent('vdo(' + mode.label + ') alert ' + (e.detail?.message || ''));
     }
    });

    await sdk.connect();
    if (version !== vdoConnectionVersion || (winner && winner !== sdk)) {
     await sdk.disconnect().catch(() => {});
     return;
    }
    captureEvent('vdo(' + mode.label + ') connected');

    if (settings.room) {
     await sdk.joinRoom({
      room: settings.room,
      ...(mode.password !== undefined ? { password: mode.password } : {})
     });
     if (version !== vdoConnectionVersion || (winner && winner !== sdk)) {
      await sdk.disconnect().catch(() => {});
      return;
     }
    }

    requestStream(true);
   };

   const results = await Promise.allSettled(modes.map(startMode));
   if (version !== vdoConnectionVersion) return;
   if (results.every(r => r.status === 'rejected')) {
    throw results[0].reason || Error('Signaling connection failed');
   }

   if (!vdoAttached) {
    $('vdoStatus').textContent = 'Connected to VDO.Ninja. Waiting for video (start SCREEN broadcast in the app)…';
    $('stop').disabled = false;
   }

   vdoRetryInterval = setInterval(() => {
    if (version !== vdoConnectionVersion || vdoAttached) {
     clearVdoTimers();
     return;
    }
    for (const req of requesters) req(false);
   }, 4500);

   vdoConnectionTimeout = setTimeout(() => {
    if (version !== vdoConnectionVersion || vdoAttached) return;
    disconnectVdo();
    $('vdoStatus').textContent = settings.hasHashParam
     ? 'No video received. Your link uses &hash= — include &password=… or turn off the room password in VDO.Ninja.'
     : 'No video received after 60s. Verify SCREEN broadcast is running in VDO.Ninja and the viewer link matches, then reconnect.';
   }, 60000);
  } catch (e) {
   if (version !== vdoConnectionVersion) return;
   disconnectVdo();
   $('vdoStatus').textContent = 'Could not connect to VDO.Ninja (' + (e?.message || 'check link and network') + ').';
  }
 };
}

if (typeof window !== 'undefined') window.parseVdoLink = parseVdoLink;
if (typeof module !== 'undefined' && module.exports) module.exports = { parseVdoLink };
