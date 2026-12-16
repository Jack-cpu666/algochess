/* Direct-track 512x512 board-only worker. Processes VideoFrames and draws only the chess board + arrow. */
importScripts('/board-render.js');

let config = {};
let baseline = null;
let stable = 0;
let lastMove = '';
let pending = false;
let pendingRevision = 0;
let generation = 0;
let frameCount = 0;
let lastReport = 0;
let lastScan = 0;
let lastDraw = 0;
let reader = null;
let writer = null;
let inputTrack = null;

const canvas = new OffscreenCanvas(512, 512);
const g = canvas.getContext('2d');
const scan = new OffscreenCanvas(256, 256);
const sg = scan.getContext('2d', { willReadFrequently: true });

function configure(c) {
 const reset =
  c.pos !== config.pos ||
  JSON.stringify(c.area) !== JSON.stringify(config.area) ||
  c.flipped !== config.flipped ||
  c.active !== config.active;
 config = c || {};
 if (reset) {
  generation++;
  baseline = null;
  stable = 0;
  lastMove = '';
  pending = false;
  pendingRevision = 0;
 }
}

function frameDimensions(frame) {
 return [frame.displayWidth || frame.codedWidth || 0, frame.displayHeight || frame.codedHeight || 0];
}

function samples(frame) {
 const [fw, fh] = frameDimensions(frame);
 const rect = BoardRender.resolveAreaRect(config.area, fw, fh);
 if (!rect) return null;
 const [sx, sy, sw, sh] = rect;
 sg.drawImage(frame, sx, sy, sw, sh, 0, 0, 256, 256);
 return BoardRender.sampleBoardFeatures(sg.getImageData(0, 0, 256, 256));
}

function scanMove(frame) {
 if (!config.active || !config.area || pending || !config.options?.length) return;
 const now = samples(frame);
 if (!now) return;
 if (!baseline) {
  baseline = now;
  return;
 }
 const match = BoardRender.matchLegalMove(baseline, now, config.options);
 if (match.status === 'promotion') {
  const key = 'promo:' + match.moves[0].m.slice(0, 4);
  stable = lastMove === key ? stable + 1 : 1;
  lastMove = key;
  if (stable === 3) {
   postMessage({ type: 'promotion', moves: match.moves });
  }
  return;
 }
 if (match.status !== 'match') {
  stable = 0;
  lastMove = '';
  return;
 }
 const o = match.move;
 stable = lastMove === o.m ? stable + 1 : 1;
 lastMove = o.m;
 if (stable < 3) return;

 baseline = now;
 stable = 0;
 lastMove = '';
 const previous = config.pos;
 config.pos = o.n;
 config.popupMove = '';
 pending = true;
 const revision = ++generation;
 pendingRevision = revision;
 postMessage({ type: 'position', pos: o.n, previous, move: o.m });

 fetch((config.apiBase || '') + '/move', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ fen: o.n }),
  signal: AbortSignal.timeout(30000)
 })
  .then(r => r.json())
  .then(d => {
   if (revision !== generation) return;
   if (d.error) throw Error(d.error);
   config.pos = d.fen;
   config.popupMove = d.best || '';
   const p = BoardRender.parseBoardPieces(d.fen);
   config.options = d.end
    ? []
    : Object.entries(d.moves || {}).map(([m, n]) => ({
       m,
       n,
       changes: [...BoardRender.parseBoardPieces(n)].flatMap((q, i) =>
        q === p[i] ? [] : [BoardRender.visualIndex(i, !!config.flipped)]
       )
      }));
   if (d.end) config.active = false;
   postMessage({ type: 'analysis', result: d, options: config.options });
  })
  .catch(e => {
   if (revision === generation) postMessage({ type: 'error', message: e.message });
  })
  .finally(() => {
   if (pendingRevision === revision) pending = false;
  });
}

function draw(frame) {
 g.fillStyle = '#101416';
 g.fillRect(0, 0, 512, 512);
 const [fw, fh] = frameDimensions(frame);
 const rect = config.area ? BoardRender.resolveAreaRect(config.area, fw, fh) : null;
 if (rect) {
  const [sx, sy, sw, sh] = rect;
  g.drawImage(frame, sx, sy, sw, sh, 0, 0, 512, 512);
  if (config.popupMove && config.popupMove.length >= 4) {
   BoardRender.drawMoveArrow(g, config.popupMove, 512, !!config.flipped);
  }
 } else {
  BoardRender.drawBoardCanvas(g, config.pos || '', 512, !!config.flipped, config.popupMove || '');
 }
}

async function start(track) {
 inputTrack = track;
 const processor = new MediaStreamTrackProcessor({ track, maxBufferSize: 1 });
 const generator = new VideoTrackGenerator();
 reader = processor.readable.getReader();
 writer = generator.writable.getWriter();
 postMessage({ type: 'output', track: generator.track }, [generator.track]);
 try {
  for (;;) {
   const { value: frame, done } = await reader.read();
   if (done) break;
   try {
    const now = performance.now();
    if (now - lastDraw < 65) continue;
    lastDraw = now;
    if (now - lastScan > 150) {
     scanMove(frame);
     lastScan = now;
    }
    draw(frame);
    const output = new VideoFrame(canvas, { timestamp: frame.timestamp });
    try {
     await writer.write(output);
    } finally {
     output.close();
    }
    frameCount++;
    if (now - lastReport > 800) {
     lastReport = now;
     postMessage({ type: 'frames', count: frameCount });
    }
   } finally {
    frame.close();
   }
  }
  postMessage({ type: 'ended' });
 } catch (e) {
  postMessage({ type: 'error', message: e.message });
 } finally {
  try { reader?.releaseLock(); } catch {}
  await writer?.close().catch(() => {});
  try { inputTrack?.stop(); } catch {}
 }
}

onmessage = ({ data: d }) => {
 if (d.type === 'probe') {
  postMessage({
   type: 'supported',
   supported:
    typeof MediaStreamTrackProcessor === 'function' &&
    typeof VideoTrackGenerator === 'function' &&
    typeof OffscreenCanvas === 'function'
  });
 } else if (d.type === 'configure') {
  configure(d.config);
 } else if (d.type === 'start') {
  start(d.track);
 }
};
