let captureWorker=null,workerPipelineEnabled=false,workerOutputStream=null,capturePipelineGeneration=0;
function syncCaptureWorker(){
 if(!captureWorker)return;
 captureWorker.postMessage({type:'configure',config:{area,pos,flipped,popupMove,active,options}});
}
function stopCaptureWorker(){
 capturePipelineGeneration++;
 captureWorker?.terminate();captureWorker=null;workerPipelineEnabled=false;
 if(workerOutputStream){
  workerOutputStream.getTracks().forEach(t=>t.stop());workerOutputStream=null;
  popupVideo.srcObject=null;popupStream=null;preparePopup();
 }
}
async function startCaptureWorker(track){
 stopCaptureWorker();
 let attempt=capturePipelineGeneration,worker=new Worker('/capture-worker.js'),copy;
 captureWorker=worker;
 worker.onmessage=({data:d})=>{
  if(attempt!==capturePipelineGeneration)return;
  if(d.type==='supported'){
   if(!d.supported){captureEvent('direct-track pipeline unavailable');worker.terminate();captureWorker=null;
   if(captureSourceKind==='VDO.Ninja native broadcast'){
    clearInterval(popupTimer);popupVideo.srcObject=stream;popupVideo.play().catch(()=>{});
    $('vdoStatus').textContent='Native feed connected. This browser supports the raw video popup, but worker arrows are unavailable.';
   }return}
   try{copy=track.clone();syncCaptureWorker();worker.postMessage({type:'start',track:copy},[copy])}
   catch(e){copy?.stop();captureEvent('track transfer unavailable');stopCaptureWorker()}
  }else if(d.type==='output'){
   workerPipelineEnabled=true;clearInterval(popupTimer);popupStream?.getTracks().forEach(t=>t.stop());
   workerOutputStream=new MediaStream([d.track]);popupVideo.srcObject=workerOutputStream;popupVideo.play().catch(()=>{});
   $('popupPreview').hidden=false;captureEvent('direct-track worker active');
  }else if(d.type==='frames'){
   lastCaptureFrameAt=Date.now();captureFrameCount=Math.max(captureFrameCount,d.count);
  }else if(d.type==='position'){
   stack.push(d.previous);pos=d.pos;popupMove='';render();$('san').textContent='…';$('path').textContent='';
   $('tracking').textContent='Worker tracked '+d.move;
  }else if(d.type==='analysis'){
   let r=d.result;pos=r.fen;render(r.best);options=d.options;
   $('san').textContent=r.san||'—';$('path').textContent=r.best||r.end||'';
   $('mode').textContent=r.mode;$('note').textContent='Direct-track worker analysis.';
   if(r.end)active=false;
  }else if(d.type==='error'){
   captureEvent('worker error '+d.message);$('captureHealth').textContent='Direct capture error. Stop and share again.';active=false;
  }else if(d.type==='ended'){
   captureEvent('worker input ended');$('captureHealth').textContent='Screen capture ended. Share again.';active=false;
  }
 };
 worker.onerror=()=>{captureEvent('direct-track worker failed');stopCaptureWorker()};
 worker.postMessage({type:'probe'});
}
