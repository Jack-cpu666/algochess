/* Original direct-track board processing. No HTML video or page drawing timers. */
let config={},baseline,stable=0,lastMove='',pending=false,generation=0,frameCount=0,lastReport=0,lastScan=0,lastDraw=0,reader,writer,inputTrack;
const canvas=new OffscreenCanvas(512,552),g=canvas.getContext('2d');
const scan=new OffscreenCanvas(256,256),sg=scan.getContext('2d',{willReadFrequently:true});
const boardPieces=f=>f.split(' ')[0].replaceAll('/','').replace(/[1-8]/g,n=>'.'.repeat(+n));
const visual=i=>config.flipped?63-i:i;
function configure(c){
 let reset=c.pos!==config.pos||JSON.stringify(c.area)!==JSON.stringify(config.area)||c.flipped!==config.flipped||c.active!==config.active;
 config=c;if(reset){generation++;baseline=null;stable=0;lastMove=''}
}
function samples(frame){
 sg.drawImage(frame,...config.area,0,0,256,256);
 let d=sg.getImageData(0,0,256,256).data;
 return Array.from({length:64},(_,i)=>{
  let o=4*((i>>3)*8192+i%8*32),v=[];
  for(let y=4;y<29;y+=2)for(let x=4;x<29;x+=2){
   let t=o+4*(256*y+x),l=(d[t]+2*d[t+1]+d[t+2])/4,b=(d[o+2056]+2*d[o+2057]+d[o+2058])/4;
   v.push(Math.abs(l-b)<24?0:l>200?1:l<85?-1:(l-b)/180);
  }return v;
 });
}
function scanMove(frame){
 if(!config.active||!config.area||pending||!config.options?.length)return;
 let now=samples(frame);
 if(!baseline){baseline=now;return}
 let changed=now.flatMap((v,i)=>v.reduce((s,x,k)=>s+Math.abs(x-baseline[i][k]),0)/v.length>.105?[i]:[]);
 let matches=config.options.filter(o=>o.changes.length===changed.length&&o.changes.every(i=>changed.includes(i)));
 if(matches.length!==1){stable=0;return}
 let o=matches[0];stable=lastMove===o.m?stable+1:1;lastMove=o.m;if(stable<3)return;
 baseline=now;stable=0;let previous=config.pos;config.pos=o.n;config.popupMove='';pending=true;
 let revision=++generation;
 postMessage({type:'position',pos:o.n,previous,move:o.m});
 fetch('/move',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({fen:o.n}),signal:AbortSignal.timeout(30000)})
 .then(r=>r.json()).then(d=>{
  if(revision!==generation)return;
  if(d.error)throw Error(d.error);
  config.pos=d.fen;config.popupMove=d.best||'';
  let p=boardPieces(d.fen);
  config.options=Object.entries(d.moves||{}).map(([m,n])=>({m,n,changes:[...boardPieces(n)].flatMap((q,i)=>q===p[i]?[]:[visual(i)])}));
  if(d.end)config.active=false;
  postMessage({type:'analysis',result:d,options:config.options});
 }).catch(e=>postMessage({type:'error',message:e.message})).finally(()=>{pending=false});
}
function draw(frame){
 g.fillStyle='#101416';g.fillRect(0,0,512,552);
 if(config.area)g.drawImage(frame,...config.area,0,0,512,512);
 else g.drawImage(frame,0,0,512,512);
 let m=config.popupMove;
 if(m&&config.active){
  const center=s=>{let i=visual((8-Number(s[1]))*8+s.charCodeAt(0)-97);return [(i%8+.5)*64,((i>>3)+.5)*64]};
  let [x,y]=center(m.slice(0,2)),[u,v]=center(m.slice(2,4)),a=Math.atan2(v-y,u-x);
  g.strokeStyle=g.fillStyle='#ffb343';g.lineWidth=13;g.lineCap='round';g.beginPath();g.moveTo(x,y);g.lineTo(u-14*Math.cos(a),v-14*Math.sin(a));g.stroke();
  g.beginPath();g.moveTo(u,v);g.lineTo(u-29*Math.cos(a-.5),v-29*Math.sin(a-.5));g.lineTo(u-29*Math.cos(a+.5),v-29*Math.sin(a+.5));g.closePath();g.fill();
 }
 g.fillStyle='#a9ecc8';g.font='18px sans-serif';g.textAlign='center';
 g.fillText(!config.active?'Board preview · tracking paused':pending?'Ember · thinking…':m?'Ember · '+m.slice(0,2)+' → '+m.slice(2):'Ember · watching',256,538);
}
async function start(track){
 inputTrack=track;
 let processor=new MediaStreamTrackProcessor({track,maxBufferSize:1}),generator=new VideoTrackGenerator();
 reader=processor.readable.getReader();writer=generator.writable.getWriter();
 postMessage({type:'output',track:generator.track},[generator.track]);
 try{
  for(;;){
   let {value:frame,done}=await reader.read();if(done)break;
   try{
    let now=performance.now();
    if(now-lastDraw<65)continue;lastDraw=now;
    if(now-lastScan>170){scanMove(frame);lastScan=now}
    draw(frame);
    let output=new VideoFrame(canvas,{timestamp:frame.timestamp});
    try{await writer.write(output)}finally{output.close()}
    frameCount++;
    if(now-lastReport>800){lastReport=now;postMessage({type:'frames',count:frameCount})}
   }finally{frame.close()}
  }
  postMessage({type:'ended'});
 }catch(e){postMessage({type:'error',message:e.message})}
 finally{reader.releaseLock();await writer.close().catch(()=>{});inputTrack.stop()}
}
onmessage=({data:d})=>{
 if(d.type==='probe')postMessage({type:'supported',supported:typeof MediaStreamTrackProcessor==='function'&&typeof VideoTrackGenerator==='function'&&typeof OffscreenCanvas==='function'});
 else if(d.type==='configure')configure(d.config);
 else if(d.type==='start')start(d.track);
};
