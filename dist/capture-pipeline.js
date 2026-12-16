/* Direct-track worker bridge with seamless fallback to the 512x512 main-thread board canvas. */
let captureWorker = null;
let workerPipelineEnabled = false;
let workerOutputStream = null;
let capturePipelineGeneration = 0;

function syncCaptureWorker() {
 if (!captureWorker) return;
 captureWorker.postMessage({
  type: 'configure',
  config: { area, pos, flipped, popupMove, active, options, apiBase }
 });
}

function stopCaptureWorker() {
 capturePipelineGeneration++;
 if (captureWorker) {
  try { captureWorker.terminate(); } catch {}
  captureWorker = null;
 }
 workerPipelineEnabled = false;
 if (workerOutputStream) {
  workerOutputStream.getTracks().forEach(t => { try { t.stop(); } catch {} });
  workerOutputStream = null;
 }
 if (typeof popupVideo !== 'undefined' && typeof popupStream !== 'undefined' && popupVideo.srcObject !== popupStream) {
  popupVideo.srcObject = null;
  popupStream = null;
 }
 if (typeof preparePopup === 'function') preparePopup();
}

async function startCaptureWorker(track) {
 stopCaptureWorker();
 if (!track || typeof Worker !== 'function') return;
 const attempt = capturePipelineGeneration;
 let worker;
 try {
  worker = new Worker('/capture-worker.js');
 } catch (e) {
  captureEvent('worker init unavailable');
  return;
 }
 captureWorker = worker;
 let copy = null;

 worker.onmessage = ({ data: d }) => {
  if (attempt !== capturePipelineGeneration) return;
  if (d.type === 'supported') {
   if (!d.supported) {
    captureEvent('direct-track pipeline unavailable; using canvas popup');
    try { worker.terminate(); } catch {}
    captureWorker = null;
    workerPipelineEnabled = false;
    // Keep the 512x512 cropped board-only canvas popup running (never hijack with raw stream!).
    if (typeof preparePopup === 'function') preparePopup();
    return;
   }
   try {
    copy = track.clone();
    syncCaptureWorker();
    worker.postMessage({ type: 'start', track: copy }, [copy]);
   } catch (e) {
    try { copy?.stop(); } catch {}
    captureEvent('track transfer unavailable; using canvas popup');
    stopCaptureWorker();
   }
  } else if (d.type === 'output') {
   workerPipelineEnabled = true;
   if (typeof stopPopupCanvasLoop === 'function') stopPopupCanvasLoop();
   if (typeof popupStream !== 'undefined' && popupStream) {
    popupStream.getTracks().forEach(t => { try { t.stop(); } catch {} });
    popupStream = null;
   }
   workerOutputStream = new MediaStream([d.track]);
   popupVideo.muted = true;
   popupVideo.srcObject = workerOutputStream;
   popupVideo.play().catch(() => {});
   captureEvent('direct-track worker active');
  } else if (d.type === 'frames') {
   lastCaptureFrameAt = Date.now();
   captureFrameCount = Math.max(captureFrameCount, d.count);
  } else if (d.type === 'position') {
   serial++;
   clearPromotionPrompt();
   stack.push(d.previous);
   pos = d.pos;
   render('');
   $('san').textContent = '…';
   $('path').textContent = '';
   $('tracking').textContent = 'Tracking · last move ' + d.move;
  } else if (d.type === 'promotion') {
   if (!pendingPromotions.length && d.moves?.length) {
    $('tracking').textContent = 'Pawn promotion detected on ' + d.moves[0].m.slice(2, 4) + '. Choose piece below.';
    showPromotionPrompt(d.moves, 'Detected promotion');
   }
  } else if (d.type === 'analysis') {
   serial++;
   const r = d.result;
   pos = r.fen;
   options = d.options || [];
   render(r.best || '');
   $('san').textContent = r.san || '—';
   $('path').textContent = r.best ? r.best.slice(0, 2) + ' → ' + r.best.slice(2) : (r.end || '');
   $('mode').textContent = r.mode;
   $('note').textContent = r.mode.includes('missing')
    ? 'Add your trusted notebook and Round 119 checkpoint beside board_ui.py and restart.'
    : 'Round 119 preferences enabled.';
   if (r.end) pause();
  } else if (d.type === 'error') {
   captureEvent('worker error ' + d.message);
   $('tracking').textContent = 'Tracking paused: ' + (d.message || 'Direct capture error.');
   pause();
  } else if (d.type === 'ended') {
   captureEvent('worker input ended');
   $('captureHealth').textContent = 'Screen capture ended. Share or reconnect.';
   pause();
  }
 };

 worker.onerror = () => {
  if (attempt !== capturePipelineGeneration) return;
  captureEvent('direct-track worker failed; using canvas popup');
  stopCaptureWorker();
 };

 worker.postMessage({ type: 'probe' });
}
