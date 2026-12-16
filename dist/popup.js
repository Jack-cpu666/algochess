/* Live 512x512 board-only video with accurately placed move arrows and native Picture in Picture. */
const popupCanvas = document.createElement('canvas');
const popupVideo = document.createElement('video');
popupCanvas.width = 512;
popupCanvas.height = 512;
popupVideo.muted = true;
popupVideo.playsInline = true;
popupVideo.autoplay = true;
popupVideo.setAttribute('muted', '');
popupVideo.setAttribute('playsinline', '');
popupVideo.setAttribute('autopictureinpicture', '');
popupVideo.style.cssText = 'display:block;width:100%;max-width:300px;aspect-ratio:1;margin:10px auto 0;background:#101416;border-radius:10px;border:1px solid #3c464a';
popupVideo.controls = false;
$('popupPreview').append(popupVideo);

const pg = popupCanvas.getContext('2d');
let popupStream = null;
let popupTimer = null;

function drawPopup() {
 pg.fillStyle = '#101416';
 pg.fillRect(0, 0, 512, 512);
 const canDrawLive = typeof hasLiveVideo === 'function' && hasLiveVideo() && area;
 if (canDrawLive) {
  const rect = BoardRender.resolveAreaRect(area, video.videoWidth, video.videoHeight);
  if (rect) {
   const [sx, sy, sw, sh] = rect;
   pg.drawImage(video, sx, sy, sw, sh, 0, 0, 512, 512);
   if (popupMove && popupMove.length >= 4) {
    BoardRender.drawMoveArrow(pg, popupMove, 512, flipped);
   }
   return;
  }
 }
 BoardRender.drawBoardCanvas(pg, pos, 512, flipped, popupMove);
}

function stopPopupCanvasLoop() {
 if (popupTimer) {
  clearInterval(popupTimer);
  popupTimer = null;
 }
}

function preparePopup() {
 if (typeof workerPipelineEnabled !== 'undefined' && workerPipelineEnabled) return true;
 const trackAlive = popupStream && popupStream.getVideoTracks().some(t => t.readyState === 'live');
 if (trackAlive) {
  if (popupVideo.srcObject !== popupStream) {
   popupVideo.srcObject = popupStream;
  }
  if (!popupTimer) {
   popupTimer = setInterval(drawPopup, 67);
  }
  drawPopup();
  popupVideo.play().catch(() => {});
  return true;
 }
 if (typeof popupCanvas.captureStream !== 'function') return false;
 drawPopup();
 popupStream = popupCanvas.captureStream(15);
 popupVideo.muted = true;
 popupVideo.srcObject = popupStream;
 // Draw once after captureStream so the first frame is pushed immediately.
 drawPopup();
 popupStream.getVideoTracks()[0]?.requestFrame?.();
 stopPopupCanvasLoop();
 popupTimer = setInterval(drawPopup, 67);
 popupVideo.play().catch(() => {});
 return true;
}

$('popup').onclick = async () => {
 try {
  if (document.pictureInPictureElement) {
   await document.exitPictureInPicture();
   return;
  }
  if (popupVideo.webkitPresentationMode === 'picture-in-picture') {
   popupVideo.webkitSetPresentationMode('inline');
   return;
  }
  if (!preparePopup()) {
   throw Error('This browser cannot turn the live board into a floating video.');
  }
  // Safari requires webkitSetPresentationMode synchronously inside the click gesture.
  if (popupVideo.webkitSetPresentationMode && popupVideo.webkitSupportsPresentationMode?.('picture-in-picture')) {
   if (popupVideo.readyState < 2) {
    $('popupPreview').hidden = false;
    $('popupStatus').textContent = 'Preparing the board video. Tap Pop-up window again in a moment.';
    await popupVideo.play();
    return;
   }
   popupVideo.webkitSetPresentationMode('picture-in-picture');
  } else if (popupVideo.requestPictureInPicture && document.pictureInPictureEnabled) {
   if (popupVideo.readyState < 2) {
    drawPopup();
    popupStream?.getVideoTracks()[0]?.requestFrame?.();
    await popupVideo.play();
    await waitForVideoReady(popupVideo, 2000);
   }
   await popupVideo.requestPictureInPicture();
  } else {
   throw Error('Floating video is unavailable in this browser. The live board preview can stay open on this page.');
  }
  $('popupStatus').textContent = 'Floating board opened (chess board only).';
 } catch (e) {
  popupVideo.controls = true;
  $('popupPreview').hidden = false;
  $('popupStatus').textContent = e.message || 'Could not open Picture in Picture. Try the video’s PiP button.';
 }
};

popupVideo.addEventListener('webkitpresentationmodechanged', () => {
 $('popup').textContent = popupVideo.webkitPresentationMode === 'picture-in-picture' ? 'Close pop-up' : 'Pop-up window';
});
popupVideo.addEventListener('enterpictureinpicture', () => {
 $('popup').textContent = 'Close pop-up';
});
popupVideo.addEventListener('leavepictureinpicture', () => {
 $('popup').textContent = 'Pop-up window';
});

$('showPopupPreview').onclick = () => {
 preparePopup();
 $('popupPreview').hidden = !$('popupPreview').hidden;
};

document.addEventListener('visibilitychange', () => {
 if (popupStream && !workerPipelineEnabled) popupVideo.play().catch(() => {});
 if (document.visibilityState === 'visible') {
  drawPopup();
  popupStream?.getVideoTracks()[0]?.requestFrame?.();
 }
});

preparePopup();
