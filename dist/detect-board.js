/* Original board locator. Scores repeated colors across an eight-by-eight grid. */
function detectBoard(image) {
 const {width:W,height:H,data}=image,min=Math.min(W,H);
 if(min<80)return null;
 function score(x,y,s){
  let sum=[0,0],sq=[0,0],n=[0,0];
  for(let r=0;r<8;r++)for(let c=0;c<8;c++){
   let values=[];
   for(let dy of [.19,.81])for(let dx of [.19,.81]){
    let p=4*(Math.min(H-1,Math.floor(y+(r+dy)*s/8))*W+Math.min(W-1,Math.floor(x+(c+dx)*s/8)));
    values.push((data[p]+2*data[p+1]+data[p+2])/4);
   }
   values.sort((a,b)=>a-b);
   let v=(values[1]+values[2])/2,k=(r+c)%2;
   sum[k]+=v;sq[k]+=v*v;n[k]++;
  }
  let a=sum[0]/32,b=sum[1]/32,contrast=Math.abs(a-b);
  let noise=Math.sqrt(Math.max(0,(sq[0]+sq[1])/64-(a*a+b*b)/2));
  let edge=0;
  const lum=(x,y)=>{let i=4*(Math.max(0,Math.min(H-1,Math.floor(y)))*W+Math.max(0,Math.min(W-1,Math.floor(x))));return (data[i]+2*data[i+1]+data[i+2])/4};
  for(let k=1;k<8;k++)for(let j=0;j<8;j++){
   let a=x+k*s/8,b=y+(j+.18)*s/8;
   edge+=Math.abs(lum(a-1,b)-lum(a+1,b));
   a=x+(j+.18)*s/8;b=y+k*s/8;
   edge+=Math.abs(lum(a,b-1)-lum(a,b+1));
  }
  return contrast-1.8*noise+.65*edge/112;
 }
 let best=[];
 function add(x,y,s){
  if(x<0||y<0||x+s>W||y+s>H)return;
  let q={x,y,s,score:score(x,y,s)};best.push(q);best.sort((a,b)=>b.score-a.score);if(best.length>12)best.pop();
 }
 for(let s=80;s<=min;s*=1.085){
  let step=Math.max(3,s/28);
  for(let y=0;y<=H-s;y+=step)for(let x=0;x<=W-s;x+=step)add(x,y,s);
 }
 let seeds=best.slice();best=[];
 for(let q of seeds)for(let ds=-q.s*.045;ds<=q.s*.045;ds+=Math.max(1,q.s/120))
  for(let dy=-q.s/28;dy<=q.s/28;dy+=Math.max(1,q.s/120))
   for(let dx=-q.s/28;dx<=q.s/28;dx+=Math.max(1,q.s/120))add(q.x+dx,q.y+dy,q.s+ds);
 let q=best[0];return q&&q.score>14?q:null;
}
if(typeof module!=='undefined')module.exports=detectBoard;
