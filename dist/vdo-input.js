/* VDO.Ninja is used solely for video transport. Ember retains its own search. */
let vdoReceiver=null,vdoConnectionVersion=0,vdoConnectionTimeout=null,vdoAttached=false;
function parseVdoLink(text){
 text=text.trim();if(!text)throw Error('Paste the viewer link from VDO.Ninja.');
 if(/^[A-Za-z0-9_]{6,128}$/.test(text))return {streamID:text};
 let url;try{url=new URL(text)}catch{throw Error('Use a VDO.Ninja viewer link or Stream ID.')}
 if(url.protocol!=='https:'||!['vdo.ninja','www.vdo.ninja'].includes(url.hostname)||url.username||url.password)throw Error('Use the HTTPS viewer link from vdo.ninja.');
 let streamID=url.searchParams.get('view')||url.searchParams.get('pull');
 if(!streamID||!/^[A-Za-z0-9_]{1,128}$/.test(streamID))throw Error('The viewer link needs a valid view Stream ID.');
 if(url.searchParams.has('whep')||url.searchParams.has('whip'))throw Error('Use the normal VDO.Ninja viewer link, with WHIP mode off in the app.');
 if(url.searchParams.has('wss')||url.searchParams.has('wss2')||url.searchParams.has('salt'))throw Error('Use the app’s default VDO.Ninja server and salt for this connection.');
 let result={streamID};
 if(url.searchParams.has('password')){
  let password=url.searchParams.get('password');try{password=decodeURIComponent(password)}catch{}
  result.password=password==='false'?false:password;
 }
 let room=url.searchParams.get('room');if(room)result.room=room;
 return result;
}
function loadVdoSDK(){
 if(window.VDONinjaSDK)return Promise.resolve();
 return new Promise((resolve,reject)=>{
  let s=document.createElement('script');s.src='/vendor/vdoninja-sdk-1.6.2.min.js';s.onload=resolve;s.onerror=()=>{s.remove();reject(Error('Could not load the video receiver. Reload and try again.'))};document.head.append(s);
 });
}
function disconnectVdo(){
 ++vdoConnectionVersion;clearTimeout(vdoConnectionTimeout);vdoConnectionTimeout=null;
 let old=vdoReceiver;vdoReceiver=null;vdoAttached=false;
 old?.disconnect().catch(()=>{});
 $('connectVdo').disabled=false;
}
async function attachVdoTrack(track,version){
 if(version!==vdoConnectionVersion||track.kind!=='video')return;
 if(vdoAttached)return;vdoAttached=true;clearTimeout(vdoConnectionTimeout);
 stream=new MediaStream([track]);video.srcObject=stream;captureSourceKind='VDO.Ninja native broadcast';
 track.onended=()=>{if(version===vdoConnectionVersion){stop();$('vdoStatus').textContent='Native video ended. Restart the broadcast in VDO.Ninja and reconnect.'}};
 track.onmute=()=>captureEvent('native feed muted');track.onunmute=()=>captureEvent('native feed resumed');
 try{
  await video.play();if(version!==vdoConnectionVersion)return;
  lastCaptureFrameAt=Date.now();startCaptureWorker(track);
  $('stop').disabled=$('crop').disabled=$('auto').disabled=false;
  $('vdoStatus').textContent='Native screen feed connected. Select and accept the board, then Track moves.';
  $('connectVdo').disabled=false;selectArea();
  if(!candidate){if(video.videoHeight/video.videoWidth>1.8)phonePreset();else autoDetect()}
 }catch(e){$('vdoStatus').textContent='Video arrived. Tap Play on the source video, then Adjust board crop.';$('crop').disabled=false;$('stop').disabled=false;$('connectVdo').disabled=false}
}
$('connectVdo').onclick=async()=>{
 let settings;
 try{settings=parseVdoLink($('vdoLink').value)}catch(e){$('vdoStatus').textContent=e.message;return}
 stop();let version=++vdoConnectionVersion;
 $('connectVdo').disabled=true;$('vdoStatus').textContent='Connecting to the native broadcast…';
 try{
  await loadVdoSDK();if(version!==vdoConnectionVersion)return;
  let sdk=new VDONinjaSDK({salt:'vdo.ninja',host:'wss://wss.vdo.ninja',debug:false,...('password'in settings?{password:settings.password}:{})});
  vdoReceiver=sdk;
  sdk.addEventListener('track',e=>{if(e.detail?.track)attachVdoTrack(e.detail.track,version)});
  sdk.addEventListener('connectionFailed',()=>{if(version===vdoConnectionVersion)$('vdoStatus').textContent='Connection failed. Check the app is broadcasting and the viewer link matches.'});
  sdk.addEventListener('reconnecting',()=>{if(version===vdoConnectionVersion)$('vdoStatus').textContent='Reconnecting to native video…'});
  await sdk.connect();if(version!==vdoConnectionVersion){await sdk.disconnect();return}
  if(settings.room)await sdk.joinRoom({room:settings.room,...('password'in settings?{password:settings.password}:{})});
  await sdk.view(settings.streamID,{audio:false,video:true,downloads:false,allowresources:false});
  if(version!==vdoConnectionVersion||vdoAttached)return;
  $('vdoStatus').textContent='Waiting for video. Start SCREEN broadcasting in VDO.Ninja, then leave it running.';
  vdoConnectionTimeout=setTimeout(()=>{
   if(version!==vdoConnectionVersion||vdoAttached)return;
   disconnectVdo();$('vdoStatus').textContent='No video received. Check the app is broadcasting, verify its viewer link, then reconnect.';
  },45000);
 }catch(e){if(version!==vdoConnectionVersion)return;disconnectVdo();$('vdoStatus').textContent='Could not connect to native video. Check your link, app and network.'}
};
