/* Shared chess board renderer (Staunton vector pieces, accurate arrows, normalized crop, move matcher).
 * Works in browser window, Dedicated Web Worker (importScripts), and CommonJS (Node tests). */
(function (root) {
 'use strict';

 const LIGHT_SQ = '#e4dfcc';
 const DARK_SQ = '#729487';
 const MARK_TINT = 'rgba(255, 179, 67, 0.34)';
 const ARROW_FILL = 'rgba(255, 179, 67, 0.92)';
 const ARROW_STROKE = 'rgba(16, 20, 22, 0.78)';
 const WHITE_FILL = '#ffffff';
 const WHITE_STROKE = '#1a2024';
 const BLACK_FILL = '#1c2226';
 const BLACK_STROKE = '#101417';
 const BLACK_DETAIL = '#e8eeec';

 // Clean Staunton chess piece vector shapes in a 45x45 coordinate space.
 // White pieces: bright white fill + crisp dark outlines & internal accents.
 // Black pieces: rich charcoal-black fill + crisp light internal accents so they pop on dark squares.
 const PIECE_SHAPES = {
  P: [
   { d: 'M22.5 9c-2.21 0-4 1.79-4 4 0 .89.29 1.71.78 2.38C17.33 16.5 16 18.59 16 21c0 2.03.94 3.84 2.41 5.03-3 1.06-7.41 5.55-7.41 13.47h23c0-7.92-4.41-12.41-7.41-13.47 1.47-1.19 2.41-3 2.41-5.03 0-2.41-1.33-4.5-3.28-5.62.49-.67.78-1.49.78-2.38 0-2.21-1.79-4-4-4z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.6 }
  ],
  p: [
   { d: 'M22.5 9c-2.21 0-4 1.79-4 4 0 .89.29 1.71.78 2.38C17.33 16.5 16 18.59 16 21c0 2.03.94 3.84 2.41 5.03-3 1.06-7.41 5.55-7.41 13.47h23c0-7.92-4.41-12.41-7.41-13.47 1.47-1.19 2.41-3 2.41-5.03 0-2.41-1.33-4.5-3.28-5.62.49-.67.78-1.49.78-2.38 0-2.21-1.79-4-4-4z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.6 },
   { d: 'M18.6 25.8h7.8M13.8 36.2h17.4', fill: 'none', stroke: BLACK_DETAIL, lw: 1.2 }
  ],
  R: [
   { d: 'M9 39h27v-3H9v3zM12 36v-4h21v4H12zM11 14V9h4v2h5V9h5v2h5V9h4v5', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M34 14l-3 3H14l-3-3', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M31 17v12.5H14V17', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M31 29.5l1.5 2.5h-20l1.5-2.5', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M11 14h23', fill: 'none', stroke: WHITE_STROKE, lw: 1.5 }
  ],
  r: [
   { d: 'M9 39h27v-3H9v3zM12.5 32l1.5-2.5h17l1.5 2.5h-20zM12 36v-4h21v4H12z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M14 29.5v-13h17v13H14zM14 16.5L11 14h23l-3 2.5H14zM11 14V9h4v2h5V9h5v2h5V9h4v5H11z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M12 35.5h21M13 31.5h19M14 29.5h17M14 16.5h17M11 14h23', fill: 'none', stroke: BLACK_DETAIL, lw: 1.1 }
  ],
  N: [
   { d: 'M22 10c10.5 1 16.5 8 16 29H15c0-9 10-6.5 8-21', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M24 18c.38 2.91-5.55 7.37-8 9-3 2-2.82 4.34-5 4-1.042-.94 1.41-3.04 0-3-1 0 .19 1.23-1 2-1 0-4.003 1-4-4 0-2 6-12 6-12s1.89-1.9 2-3.5c-.73-.994-.5-2-.5-3 1-1 3 2.5 3 2.5h2s.78-1.992 2.5-3c1 0 1 3 1 3', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { circle: [9.5, 25.5, 0.9], fill: WHITE_STROKE, stroke: 'none', lw: 0 },
   { circle: [15.0, 15.5, 1.15], fill: WHITE_STROKE, stroke: 'none', lw: 0 }
  ],
  n: [
   { d: 'M22 10c10.5 1 16.5 8 16 29H15c0-9 10-6.5 8-21', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M24 18c.38 2.91-5.55 7.37-8 9-3 2-2.82 4.34-5 4-1.042-.94 1.41-3.04 0-3-1 0 .19 1.23-1 2-1 0-4.003 1-4-4 0-2 6-12 6-12s1.89-1.9 2-3.5c-.73-.994-.5-2-.5-3 1-1 3 2.5 3 2.5h2s.78-1.992 2.5-3c1 0 1 3 1 3', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { circle: [9.5, 25.5, 0.9], fill: BLACK_DETAIL, stroke: 'none', lw: 0 },
   { circle: [15.0, 15.5, 1.2], fill: BLACK_DETAIL, stroke: 'none', lw: 0 },
   { d: 'M24.55 10.4l-.45 1.45.5.15c3.15 1 5.65 2.49 7.9 6.75S35.75 29.06 35.25 39h1.25c.5-10.05-1.1-16.75-3.4-21.05-2.3-4.3-5.15-6.25-8.55-7.55z', fill: BLACK_DETAIL, stroke: 'none', lw: 0 },
   { d: 'M15.5 37.5h22', fill: 'none', stroke: BLACK_DETAIL, lw: 1.1 }
  ],
  B: [
   { d: 'M9 36c3.39-.97 10.11.43 13.5-2 3.39 2.43 10.11 1.03 13.5 2 0 0 1.65.54 3 2-.68.97-1.65.99-3 .5-3.39-.97-10.11.46-13.5-1-3.39 1.46-10.11.03-13.5 1-1.354.49-2.323.47-3-.5 1.354-1.94 3-2 3-2z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M15 32c2.5 2.5 12.5 2.5 15 0 .5-1.5 0-2 0-2 0-2.5-2.5-4-2.5-4 5.5-1.5 6-11.5-5-15.5-11 4-10.5 14-5 15.5 0 0-2.5 1.5-2.5 4 0 0-.5.5 0 2z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { circle: [22.5, 8, 2.5], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M17.5 26h10M15 30h15m-7.5-14.5v5M20 18h5', fill: 'none', stroke: WHITE_STROKE, lw: 1.5 }
  ],
  b: [
   { d: 'M9 36c3.39-.97 10.11.43 13.5-2 3.39 2.43 10.11 1.03 13.5 2 0 0 1.65.54 3 2-.68.97-1.65.99-3 .5-3.39-.97-10.11.46-13.5-1-3.39 1.46-10.11.03-13.5 1-1.354.49-2.323.47-3-.5 1.354-1.94 3-2 3-2z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M15 32c2.5 2.5 12.5 2.5 15 0 .5-1.5 0-2 0-2 0-2.5-2.5-4-2.5-4 5.5-1.5 6-11.5-5-15.5-11 4-10.5 14-5 15.5 0 0-2.5 1.5-2.5 4 0 0-.5.5 0 2z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { circle: [22.5, 8, 2.5], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M17.5 26h10M15 30h15m-7.5-14.5v5M20 18h5', fill: 'none', stroke: BLACK_DETAIL, lw: 1.3 }
  ],
  Q: [
   { circle: [6, 12, 2.4], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.4 },
   { circle: [14, 9, 2.4], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.4 },
   { circle: [22.5, 8, 2.4], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.4 },
   { circle: [31, 9, 2.4], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.4 },
   { circle: [39, 12, 2.4], fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.4 },
   { d: 'M9 26c8.5-1.5 21-1.5 27 0l2-12-7 11V11l-5.5 13.5-3-15-3 15-5.5-14V25L7 14l2 12z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M9 26c0 2 1.5 2 2.5 4 1 1.5 1 1 .5 3.5-1.5 1-1.5 2.5-1.5 2.5-1.5 1.5.5 2.5.5 2.5 6.5 1 16.5 1 23 0 0 0 1.5-1 0-2.5 0 0 .5-1.5-1-2.5-.5-2.5-.5-2 .5-3.5 1-2 2.5-2 2.5-4-8.5-1.5-18.5-1.5-27 0z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M11.5 30c3.5-1 18.5-1 22 0M12 33.5c6-1 15-1 21 0', fill: 'none', stroke: WHITE_STROKE, lw: 1.4 }
  ],
  q: [
   { circle: [6, 12, 2.4], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.4 },
   { circle: [14, 9, 2.4], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.4 },
   { circle: [22.5, 8, 2.4], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.4 },
   { circle: [31, 9, 2.4], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.4 },
   { circle: [39, 12, 2.4], fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.4 },
   { d: 'M9 26c8.5-1.5 21-1.5 27 0l2.5-12.5L31 25l-.3-14.1-5.2 13.6-3-14.5-3 14.5-5.2-13.6L14 25 6.5 13.5 9 26z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M9 26c0 2 1.5 2 2.5 4 1 1.5 1 1 .5 3.5-1.5 1-1.5 2.5-1.5 2.5-1.5 1.5.5 2.5.5 2.5 6.5 1 16.5 1 23 0 0 0 1.5-1 0-2.5 0 0 .5-1.5-1-2.5-.5-2.5-.5-2 .5-3.5 1-2 2.5-2 2.5-4-8.5-1.5-18.5-1.5-27 0z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M11 30c3.5-1 19-1 23 0M11.5 33.5c6-1 16-1 22 0M11 38.5a35 35 1 0 0 23 0', fill: 'none', stroke: BLACK_DETAIL, lw: 1.15 }
  ],
  K: [
   { d: 'M22.5 11.63V6M20 8h5', fill: 'none', stroke: WHITE_STROKE, lw: 1.6 },
   { d: 'M22.5 25s4.5-7.5 3-10.5c0 0-1-2.5-3-2.5s-3 2.5-3 2.5c-1.5 3 3 10.5 3 10.5', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M11.5 37c5.5 3.5 15.5 3.5 21 0v-7s9-4.5 6-10.5c-4-6.5-13.5-3.5-16 4V27v-3.5c-3.5-7.5-13-10.5-16-4-3 6 5 10 5 10V37z', fill: WHITE_FILL, stroke: WHITE_STROKE, lw: 1.5 },
   { d: 'M11.5 30c5.5-3 15.5-3 21 0m-21 3.5c5.5-3 15.5-3 21 0m-21 3.5c5.5-3 15.5-3 21 0', fill: 'none', stroke: WHITE_STROKE, lw: 1.4 }
  ],
  k: [
   { d: 'M22.5 11.63V6M20 8h5', fill: 'none', stroke: BLACK_STROKE, lw: 1.7 },
   { d: 'M22.5 25s4.5-7.5 3-10.5c0 0-1-2.5-3-2.5s-3 2.5-3 2.5c-1.5 3 3 10.5 3 10.5', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M11.5 37c5.5 3.5 15.5 3.5 21 0v-7s9-4.5 6-10.5c-4-6.5-13.5-3.5-16 4V27v-3.5c-3.5-7.5-13-10.5-16-4-3 6 5 10 5 10V37z', fill: BLACK_FILL, stroke: BLACK_STROKE, lw: 1.5 },
   { d: 'M22.5 11.63V6M20 8h5', fill: 'none', stroke: BLACK_DETAIL, lw: 0.7 },
   { d: 'M11.5 30c5.5-3 15.5-3 21 0m-21 3.5c5.5-3 15.5-3 21 0m-21 3.5c5.5-3 15.5-3 21 0', fill: 'none', stroke: BLACK_DETAIL, lw: 1.15 }
  ]
 };

 const pathCache = new Map();
 function getPath2D(d) {
  let p = pathCache.get(d);
  if (!p) {
   p = new Path2D(d);
   pathCache.set(d, p);
  }
  return p;
 }

 function parseBoardPieces(fen) {
  if (typeof fen !== 'string' || !fen.trim()) return '.'.repeat(64);
  const placement = fen.trim().split(/\s+/)[0] || '';
  const expanded = placement.replaceAll('/', '').replace(/[1-8]/g, n => '.'.repeat(Number(n)));
  if (expanded.length === 64) return expanded;
  return expanded.padEnd(64, '.').slice(0, 64);
 }

 function visualIndex(boardIdx, flipped) {
  return flipped ? 63 - boardIdx : boardIdx;
 }

 function squareNameAt(boardIdx) {
  return 'abcdefgh'[boardIdx % 8] + (8 - (boardIdx >> 3));
 }

 function squareToVisual(sq, flipped) {
  if (typeof sq !== 'string' || sq.length < 2) return null;
  const file = sq.charCodeAt(0) - 97;
  const rank = 8 - Number(sq[1]);
  if (file < 0 || file > 7 || !Number.isInteger(rank) || rank < 0 || rank > 7) return null;
  const col = flipped ? 7 - file : file;
  const row = flipped ? 7 - rank : rank;
  return { col, row, idx: row * 8 + col };
 }

 function squareCenter(sq, size, flipped) {
  const pos = squareToVisual(sq, flipped);
  if (!pos) return null;
  const step = size / 8;
  return [(pos.col + 0.5) * step, (pos.row + 0.5) * step];
 }

 function arrowPolygonPoints(move, size, flipped) {
  if (typeof move !== 'string' || move.length < 4) return null;
  const from = squareCenter(move.slice(0, 2), size, flipped);
  const to = squareCenter(move.slice(2, 4), size, flipped);
  if (!from || !to) return null;
  const [x1, y1] = from;
  const [x2, y2] = to;
  const dx = x2 - x1;
  const dy = y2 - y1;
  const dist = Math.hypot(dx, dy);
  if (dist < 1) return null;
  const ux = dx / dist;
  const uy = dy / dist;
  const px = -uy;
  const py = ux;
  const sq = size / 8;
  const startOff = sq * 0.08;
  const shaftHalfW = sq * 0.115;
  const headLen = Math.min(sq * 0.44, dist * 0.46);
  const headHalfW = sq * 0.26;
  const sx = x1 + ux * startOff;
  const sy = y1 + uy * startOff;
  const bx = x2 - ux * headLen;
  const by = y2 - uy * headLen;
  return {
   points: [
    [sx + px * shaftHalfW, sy + py * shaftHalfW],
    [bx + px * shaftHalfW, by + py * shaftHalfW],
    [bx + px * headHalfW, by + py * headHalfW],
    [x2, y2],
    [bx - px * headHalfW, by - py * headHalfW],
    [bx - px * shaftHalfW, by - py * shaftHalfW],
    [sx - px * shaftHalfW, sy - py * shaftHalfW]
   ],
   from,
   to,
   promo: move.length >= 5 ? move[4].toUpperCase() : ''
  };
 }

 function pieceSvgMarkup(piece) {
  const shapes = PIECE_SHAPES[piece];
  if (!shapes) return '';
  let body = '';
  for (const s of shapes) {
   if (s.circle) {
    const [cx, cy, r] = s.circle;
    body += `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${s.fill}"${s.stroke && s.stroke !== 'none' ? ` stroke="${s.stroke}" stroke-width="${s.lw}"` : ''}/>`;
   } else {
    body += `<path d="${s.d}" fill="${s.fill}"${s.stroke && s.stroke !== 'none' ? ` stroke="${s.stroke}" stroke-width="${s.lw}" stroke-linecap="round" stroke-linejoin="round"` : ''}/>`;
   }
  }
  return `<svg class="piece-svg" viewBox="0 0 45 45" aria-hidden="true" focusable="false">${body}</svg>`;
 }

 function arrowSvgMarkup(move, flipped) {
  const geom = arrowPolygonPoints(move, 800, flipped);
  if (!geom) return '';
  const pts = geom.points.map(([x, y]) => `${x.toFixed(1)},${y.toFixed(1)}`).join(' ');
  let promo = '';
  if (geom.promo) {
   const [tx, ty] = geom.to;
   promo = `<circle cx="${(tx + 24).toFixed(1)}" cy="${(ty - 24).toFixed(1)}" r="16" fill="#101416" stroke="#ffb343" stroke-width="3"/><text x="${(tx + 24).toFixed(1)}" y="${(ty - 18).toFixed(1)}" text-anchor="middle" fill="#ffb343" font-family="system-ui,sans-serif" font-size="18" font-weight="800">${geom.promo}</text>`;
  }
  return `<svg class="board-arrow" viewBox="0 0 800 800" aria-hidden="true" focusable="false"><polygon points="${pts}" fill="${ARROW_FILL}" stroke="${ARROW_STROKE}" stroke-width="5" stroke-linejoin="round"/>${promo}</svg>`;
 }

 function drawPieceCanvas(ctx, piece, x, y, size) {
  const shapes = PIECE_SHAPES[piece];
  if (!shapes) return;
  const scale = size / 45;
  ctx.save();
  ctx.translate(x, y);
  ctx.scale(scale, scale);
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  for (const s of shapes) {
   if (s.circle) {
    const [cx, cy, r] = s.circle;
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    if (s.fill && s.fill !== 'none') {
     ctx.fillStyle = s.fill;
     ctx.fill();
    }
    if (s.stroke && s.stroke !== 'none' && s.lw > 0) {
     ctx.strokeStyle = s.stroke;
     ctx.lineWidth = s.lw;
     ctx.stroke();
    }
   } else {
    const p = getPath2D(s.d);
    if (s.fill && s.fill !== 'none') {
     ctx.fillStyle = s.fill;
     ctx.fill(p);
    }
    if (s.stroke && s.stroke !== 'none' && s.lw > 0) {
     ctx.strokeStyle = s.stroke;
     ctx.lineWidth = s.lw;
     ctx.stroke(p);
    }
   }
  }
  ctx.restore();
 }

 function drawMoveArrow(ctx, move, size, flipped) {
  const geom = arrowPolygonPoints(move, size, flipped);
  if (!geom) return;
  const sq = size / 8;
  ctx.save();
  ctx.beginPath();
  geom.points.forEach(([x, y], idx) => {
   if (idx === 0) ctx.moveTo(x, y);
   else ctx.lineTo(x, y);
  });
  ctx.closePath();
  ctx.fillStyle = ARROW_FILL;
  ctx.strokeStyle = ARROW_STROKE;
  ctx.lineWidth = Math.max(2, sq * 0.055);
  ctx.lineJoin = 'round';
  ctx.stroke();
  ctx.fill();
  if (geom.promo) {
   const [tx, ty] = geom.to;
   const r = sq * 0.16;
   const bx = Math.min(size - r - 2, tx + sq * 0.24);
   const by = Math.max(r + 2, ty - sq * 0.24);
   ctx.beginPath();
   ctx.arc(bx, by, r, 0, Math.PI * 2);
   ctx.fillStyle = '#101416';
   ctx.fill();
   ctx.strokeStyle = '#ffb343';
   ctx.lineWidth = Math.max(1.5, sq * 0.035);
   ctx.stroke();
   ctx.fillStyle = '#ffb343';
   ctx.font = `800 ${Math.round(sq * 0.2)}px system-ui,sans-serif`;
   ctx.textAlign = 'center';
   ctx.textBaseline = 'middle';
   ctx.fillText(geom.promo, bx, by + 0.5);
  }
  ctx.restore();
 }

 function drawBoardCanvas(ctx, fen, size, flipped, move) {
  const board = parseBoardPieces(fen);
  const sq = size / 8;
  const fromSq = typeof move === 'string' && move.length >= 4 ? move.slice(0, 2) : '';
  const toSq = typeof move === 'string' && move.length >= 4 ? move.slice(2, 4) : '';
  for (let j = 0; j < 64; j++) {
   const i = visualIndex(j, flipped);
   const x = (j % 8) * sq;
   const y = (j >> 3) * sq;
   const name = squareNameAt(i);
   ctx.fillStyle = (j + (j >> 3)) % 2 ? DARK_SQ : LIGHT_SQ;
   ctx.fillRect(x, y, sq, sq);
   if (name === fromSq || name === toSq) {
    ctx.fillStyle = MARK_TINT;
    ctx.fillRect(x, y, sq, sq);
   }
   const p = board[i];
   if (p !== '.') drawPieceCanvas(ctx, p, x, y, sq);
  }
  if (move && move.length >= 4) drawMoveArrow(ctx, move, size, flipped);
 }

 function normalizeArea(rect, frameW, frameH) {
  if (!rect || !frameW || !frameH) return null;
  let x, y, w, h;
  if (Array.isArray(rect)) {
   [x, y, w, h] = rect;
   if (x > 1 || y > 1 || w > 1 || h > 1) {
    x /= frameW;
    y /= frameH;
    w /= frameW;
    h /= frameH;
   }
  } else {
   ({ x, y, w, h } = rect);
  }
  if (![x, y, w, h].every(Number.isFinite) || w <= 0.01 || h <= 0.01) return null;
  x = Math.max(0, Math.min(0.99, x));
  y = Math.max(0, Math.min(0.99, y));
  w = Math.max(0.01, Math.min(1 - x, w));
  h = Math.max(0.01, Math.min(1 - y, h));
  return { x, y, w, h };
 }

 function resolveAreaRect(area, frameW, frameH) {
  if (!area || !frameW || !frameH) return null;
  let sx, sy, sw, sh;
  if (Array.isArray(area)) {
   [sx, sy, sw, sh] = area;
  } else {
   sx = area.x * frameW;
   sy = area.y * frameH;
   sw = area.w * frameW;
   sh = area.h * frameH;
  }
  if (![sx, sy, sw, sh].every(Number.isFinite)) return null;
  sx = Math.max(0, Math.min(frameW - 1, sx));
  sy = Math.max(0, Math.min(frameH - 1, sy));
  sw = Math.max(1, Math.min(frameW - sx, sw));
  sh = Math.max(1, Math.min(frameH - sy, sh));
  return [sx, sy, sw, sh];
 }

 function median4(a, b, c, d) {
  const arr = [a, b, c, d].sort((u, v) => u - v);
  return (arr[1] + arr[2]) / 2;
 }

 // Extract highlight-invariant features for all 64 visual squares from a 256x256 board image.
 function sampleBoardFeatures(imageData) {
  const d = imageData.data;
  const edgePts = [
   2 * 256 + 29,  // top-right (avoids rank digit at top-left)
   29 * 256 + 2,  // bottom-left (avoids file letter at bottom-right)
   1 * 256 + 16,  // top-center
   16 * 256 + 1   // left-center
  ];
  return Array.from({ length: 64 }, (_, i) => {
   const o = 4 * ((i >> 3) * 8192 + (i % 8) * 32);
   const r0 = d[o + 4 * edgePts[0]], r1 = d[o + 4 * edgePts[1]], r2 = d[o + 4 * edgePts[2]], r3 = d[o + 4 * edgePts[3]];
   const g0 = d[o + 4 * edgePts[0] + 1], g1 = d[o + 4 * edgePts[1] + 1], g2 = d[o + 4 * edgePts[2] + 1], g3 = d[o + 4 * edgePts[3] + 1];
   const b0 = d[o + 4 * edgePts[0] + 2], b1 = d[o + 4 * edgePts[1] + 2], b2 = d[o + 4 * edgePts[2] + 2], b3 = d[o + 4 * edgePts[3] + 2];
   const bR = median4(r0, r1, r2, r3);
   const bG = median4(g0, g1, g2, g3);
   const bB = median4(b0, b1, b2, b3);
   const bL = (bR + 2 * bG + bB) / 4;
   const v = [];
   for (let y = 4; y < 29; y += 2) {
    for (let x = 4; x < 29; x += 2) {
     const t = o + 4 * (256 * y + x);
     const R = d[t], G = d[t + 1], B = d[t + 2];
     const l = (R + 2 * G + B) / 4;
     const ldiff = l - bL;
     const cdiff = (Math.abs(R - bR) + Math.abs(G - bG) + Math.abs(B - bB)) / 3;
     if (Math.abs(ldiff) < 22 && cdiff < 22) v.push(0);
     else if (l > 195 && cdiff >= 22) v.push(1);
     else if (l < 90 && cdiff >= 22) v.push(-1);
     else v.push(Math.max(-1, Math.min(1, ldiff / 140)));
    }
   }
   return v;
  });
 }

 function matchLegalMove(baseline, now, options) {
  if (!baseline || !now || !options || !options.length) return { status: 'idle' };
  const delta = now.map((v, i) => {
   const b = baseline[i];
   let sum = 0;
   for (let k = 0; k < v.length; k++) sum += Math.abs(v[k] - b[k]);
   return sum / v.length;
  });
  const changed = [];
  for (let i = 0; i < 64; i++) if (delta[i] > 0.095) changed.push(i);

  const exact = options.filter(o => o.changes.length === changed.length && o.changes.every(i => changed.includes(i)));
  if (exact.length === 1) return { status: 'match', move: exact[0] };
  if (exact.length > 1 && exact.every(o => o.m.slice(0, 4) === exact[0].m.slice(0, 4))) {
   return { status: 'promotion', moves: exact };
  }

  // Ranked-separation fallback: handles lingering highlights on previous move squares or lower-contrast themes.
  const order = Array.from({ length: 64 }, (_, i) => i).sort((a, b) => delta[b] - delta[a]);
  const counts = [...new Set(options.map(o => o.changes.length))].sort((a, b) => b - a);
  for (const k of counts) {
   if (k < 2 || k >= 64) continue;
   const minTop = delta[order[k - 1]];
   const nextOther = delta[order[k]];
   if (minTop < 0.075) continue;
   if (minTop < Math.max(0.06, nextOther * 2.1)) continue;
   const topSet = order.slice(0, k);
   const cands = options.filter(o => o.changes.length === k && o.changes.every(i => topSet.includes(i)));
   if (cands.length === 1) return { status: 'match', move: cands[0] };
   if (cands.length > 1 && cands.every(o => o.m.slice(0, 4) === cands[0].m.slice(0, 4))) {
    return { status: 'promotion', moves: cands };
   }
  }

  if (changed.length >= 2) return { status: 'ambiguous', changedCount: changed.length };
  return { status: 'idle' };
 }

 const api = {
  LIGHT_SQ,
  DARK_SQ,
  parseBoardPieces,
  visualIndex,
  squareNameAt,
  squareToVisual,
  squareCenter,
  arrowPolygonPoints,
  pieceSvgMarkup,
  arrowSvgMarkup,
  drawPieceCanvas,
  drawMoveArrow,
  drawBoardCanvas,
  normalizeArea,
  resolveAreaRect,
  sampleBoardFeatures,
  matchLegalMove
 };

 root.BoardRender = api;
 if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof self !== 'undefined' ? self : this);
