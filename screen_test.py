import os
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv('CHROMIUM'),args=['--no-sandbox'])
 t=b.new_page()
 t.on('pageerror',lambda e:print('ERROR',e))
 t.goto('http://127.0.0.1:8765/')
 t.wait_for_function('options.length==20',timeout=5000)
 print(t.locator('#path').inner_text())
 t.evaluate("""()=>{let c=document.createElement('canvas');c.width=c.height=512;window.draw=(f)=>{let g=c.getContext('2d');for(let i=0;i<64;i++){let x=i%8*64,y=(i>>3)*64;g.fillStyle=(i+(i>>3))%2?'#80a570':'#eeeaca';g.fillRect(x,y,64,64);let p=pieces(f)[index(i)];if(p=='.')continue;g.fillStyle=p<'a'?'white':'black';g.strokeStyle='black';g.lineWidth=3;g.font='54px DejaVu Sans';g.strokeText('♟',x+7,y+51);g.fillText('♟',x+7,y+51)}};setInterval(()=>{let g=c.getContext('2d');g.fillRect(0,0,1,1)},90);draw(pos);navigator.mediaDevices.getDisplayMedia=async()=>c.captureStream(12)}""")
 t.click('#share')
 t.wait_for_timeout(400);print(t.locator('#tracking').inner_text(),t.evaluate('[video.readyState,video.videoWidth]'))
 t.wait_for_selector('#frame',timeout=3000)
 r=t.locator('#frame').bounding_box()
 t.mouse.move(r['x']+1,r['y']+1);t.mouse.down();t.mouse.move(r['x']+r['width']-1,r['y']+r['height']-1);t.mouse.up()
 for m in ['e2e4','e7e5']:
  t.click('#track');t.evaluate("m=>draw(options.find(o=>o.m==m).n)",m)
  t.wait_for_timeout(1650);print(t.locator('#tracking').inner_text(),t.locator('#fen').input_value())
  assert m in t.locator('#tracking').inner_text()
  t.click('#flip');t.evaluate('draw(pos)');t.wait_for_timeout(850)
 t.click('#stop');b.close()
