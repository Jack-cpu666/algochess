import os
from playwright.sync_api import sync_playwright

with sync_playwright() as p:
    b = p.chromium.launch(executable_path=os.getenv('CHROMIUM'), args=['--no-sandbox'])
    t = b.new_page()
    errors = []
    t.on('pageerror', lambda e: (errors.append(str(e)), print('ERROR', e)))
    t.goto('http://127.0.0.1:8765/')
    t.wait_for_function('options.length==20', timeout=5000)
    print(t.locator('#path').inner_text())

    # Verify popup canvas is strictly square 512x512 (board only, no footer bar)
    dims = t.evaluate('[popupCanvas.width, popupCanvas.height]')
    assert dims == [512, 512], f'Expected 512x512 popup canvas, got {dims}'

    # Verify SVG pieces render with white/black fills and arrow overlay exists
    svg_counts = t.evaluate("""() => ({
        pieces: document.querySelectorAll('#grid .piece-svg').length,
        arrow: document.querySelectorAll('#arrowLayer .board-arrow polygon').length
    })""")
    assert svg_counts['pieces'] == 32, f'Expected 32 pieces, got {svg_counts}'
    assert svg_counts['arrow'] == 1, f'Expected 1 move arrow, got {svg_counts}'

    # Mock getDisplayMedia with a live 512x512 canvas board
    t.evaluate("""()=>{
        let c=document.createElement('canvas');c.width=c.height=512;
        window.draw=(f)=>{
            let g=c.getContext('2d');
            BoardRender.drawBoardCanvas(g, f, 512, flipped, '');
        };
        setInterval(()=>{let g=c.getContext('2d');g.fillStyle='rgba(0,0,0,0.01)';g.fillRect(0,0,1,1)},90);
        draw(pos);
        navigator.mediaDevices.getDisplayMedia=async()=>c.captureStream(12);
    }""")
    t.click('#share')
    t.wait_for_timeout(400)
    print(t.locator('#tracking').inner_text(), t.evaluate('[video.readyState,video.videoWidth]'))
    t.wait_for_selector('#frame', timeout=3000)
    r = t.locator('#frame').bounding_box()
    t.mouse.move(r['x'] + 1, r['y'] + 1)
    t.mouse.down()
    t.mouse.move(r['x'] + r['width'] - 1, r['y'] + r['height'] - 1)
    t.mouse.up()
    t.click('#acceptBoard')
    assert t.locator('#previewWrap').is_visible()

    for m in ['e2e4', 'e7e5']:
        t.click('#track')
        t.evaluate("m=>draw(options.find(o=>o.m==m).n)", m)
        t.wait_for_timeout(1650)
        print(t.locator('#tracking').inner_text(), t.locator('#fen').input_value())
        assert m in t.locator('#tracking').inner_text()
        t.click('#flip')
        t.evaluate('draw(pos)')
        t.wait_for_timeout(300)

    t.click('#stop')
    assert not errors, f'Unexpected page errors: {errors}'
    b.close()
    print('Screen test passed')
