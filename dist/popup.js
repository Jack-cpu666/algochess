/* Live board video with move arrows and native video Picture in Picture. */
const popupCanvas=document.createElement('canvas'),popupVideo=document.createElement('video');
popupCanvas.width=512;popupCanvas.height=552;
popupVideo.muted=true;popupVideo.playsInline=true;popupVideo.autoplay=true;
popupVideo.setAttribute('playsinline','');popupVideo.setAttribute('autopictureinpicture','');
popupVideo.style.cssText='width:100%;max-height:45vh;background:#101416;border-radius:12px';
popupVideo.controls=true;
$('popupPreview').append(popupVideo);
const pg=popupCanvas.getContext('2d');let popupStream,popupTimer;
function drawPopup(){
 pg.fillStyle='#101416';pg.fillRect(0,0,512,552);
 if(area&&stream&&video.readyState>=2)pg.drawImage(video,...area,0,0,512,512);
 else{
 let board=pieces(pos);
 for(let j=0;j<64;j++){
  let i=index(j),x=j%8*64,y=(j>>3)*64,p=board[i];
  pg.fillStyle=(j+(j>>3))%2?'#729487':'#e4dfcc';pg.fillRect(x,y,64,64);
  if(p!=='.'){
   pg.font='52px "DejaVu Sans","Segoe UI Symbol",serif';pg.textAlign='center';pg.textBaseline='middle';
   pg.fillStyle=p===p.toUpperCase()?'#fff':'#24302b';pg.strokeStyle='#18231e';pg.lineWidth=1.5;
   let glyph='♚♛♜♝♞♟'['kqrbnp'.indexOf(p.toLowerCase())];pg.strokeText(glyph,x+32,y+34);pg.fillText(glyph,x+32,y+34);
  }
 }
 }
 if(popupMove&&popupMove.length>=4&&!(typeof captureIsStale==='function'&&captureIsStale())){
  function center(s){let i=(8-Number(s[1]))*8+s.charCodeAt(0)-97;i=index(i);return [(i%8+.5)*64,((i>>3)+.5)*64]}
  let [x,y]=center(popupMove.slice(0,2)),[u,v]=center(popupMove.slice(2,4)),angle=Math.atan2(v-y,u-x);
  pg.strokeStyle='#ffb343';pg.fillStyle='#ffb343';pg.lineWidth=13;pg.lineCap='round';
  pg.beginPath();pg.moveTo(x,y);pg.lineTo(u-14*Math.cos(angle),v-14*Math.sin(angle));pg.stroke();
  pg.beginPath();pg.moveTo(u,v);pg.lineTo(u-29*Math.cos(angle-.5),v-29*Math.sin(angle-.5));pg.lineTo(u-29*Math.cos(angle+.5),v-29*Math.sin(angle+.5));pg.closePath();pg.fill();
 }
 pg.fillStyle='#a9ecc8';pg.font='600 19px system-ui';pg.textAlign='center';pg.textBaseline='middle';
 pg.fillText(typeof captureIsStale==='function'&&captureIsStale()?'Capture paused · return to Safari':popupMove?'Ember · '+popupMove.slice(0,2)+' → '+popupMove.slice(2):'Ember · waiting for suggestion',256,533);
}
function preparePopup(){
 if(typeof workerPipelineEnabled!=='undefined'&&workerPipelineEnabled)return true;
 if(typeof captureSourceKind!=='undefined'&&captureSourceKind==='VDO.Ninja native broadcast'&&popupVideo.srcObject===stream)return true;
 if(popupStream)return true;
 if(typeof popupCanvas.captureStream!=='function')return false;
 $('popupPreview').hidden=false;drawPopup();popupStream=popupCanvas.captureStream(12);popupVideo.srcObject=popupStream;
 popupTimer=setInterval(drawPopup,83);popupVideo.play().catch(()=>{});
 return true;
}
$('popup').onclick=async()=>{
 try{
  if(document.pictureInPictureElement){await document.exitPictureInPicture();return}
  if(!preparePopup())throw Error('This browser cannot turn the live board into a floating video.');
  if(popupVideo.readyState<2){
   $('popupPreview').hidden=false;$('popupStatus').textContent='Preparing the video. Tap Pop-up window again when the preview starts.';
   await popupVideo.play();return;
  }
  // Safari's presentation call stays directly inside the user's click.
  if(popupVideo.webkitPresentationMode==='picture-in-picture'){popupVideo.webkitSetPresentationMode('inline');return}
  if(popupVideo.webkitSetPresentationMode&&popupVideo.webkitSupportsPresentationMode?.('picture-in-picture'))popupVideo.webkitSetPresentationMode('picture-in-picture');
  else if(popupVideo.requestPictureInPicture&&document.pictureInPictureEnabled)await popupVideo.requestPictureInPicture();
  else throw Error('Floating video is unavailable in this browser. The live preview can stay open on this page.');
  $('popupStatus').textContent='Floating board opened. Screen tracking may pause if your browser stops this page in the background.';
 }catch(e){$('popupPreview').hidden=false;$('popupStatus').textContent=e.message||'Could not open Picture in Picture. Try the video’s controls.'}
};
popupVideo.addEventListener('webkitpresentationmodechanged',()=>{$('popup').textContent=popupVideo.webkitPresentationMode==='picture-in-picture'?'Close pop-up':'Pop-up window'});
popupVideo.addEventListener('enterpictureinpicture',()=>{$('popup').textContent='Close pop-up'});
popupVideo.addEventListener('leavepictureinpicture',()=>{$('popup').textContent='Pop-up window'});
$('showPopupPreview').onclick=()=>{preparePopup();$('popupPreview').hidden=!$('popupPreview').hidden};
// Keep the media stream alive across iOS app switching and page lifecycle changes.
// The browser releases the tracks when this document is destroyed.
document.addEventListener('visibilitychange',()=>{
 if(popupStream)popupVideo.play().catch(()=>{});
 if(document.visibilityState==='visible'){drawPopup();popupStream?.getVideoTracks()[0]?.requestFrame?.()}
});
preparePopup();
