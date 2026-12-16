/* Original board locator. Scores repeated alternating square colors across an 8x8 grid. */
function detectBoard(image) {
 const { width: W, height: H, data } = image;
 const min = Math.min(W, H);
 if (min < 64) return null;

 function pixelAt(x, y) {
  const cx = Math.max(0, Math.min(W - 1, Math.floor(x)));
  const cy = Math.max(0, Math.min(H - 1, Math.floor(y)));
  return 4 * (cy * W + cx);
 }

 function colorDiff(x1, y1, x2, y2) {
  const a = pixelAt(x1, y1), b = pixelAt(x2, y2);
  return Math.hypot(data[a] - data[b], data[a + 1] - data[b + 1], data[a + 2] - data[b + 2]) / Math.sqrt(3);
 }

 function score(x, y, s) {
  let sumR = [0, 0], sumG = [0, 0], sumB = [0, 0];
  let sqSum = [0, 0];
  const cellR = new Float32Array(64);
  const cellG = new Float32Array(64);
  const cellB = new Float32Array(64);
  for (let r = 0; r < 8; r++) {
   for (let c = 0; c < 8; c++) {
    // Sample 4 corner-biased points per square (less covered by centered pieces).
    const rs = [], gs = [], bs = [];
    for (const dy of [0.16, 0.84]) {
     for (const dx of [0.16, 0.84]) {
      const p = pixelAt(x + (c + dx) * s / 8, y + (r + dy) * s / 8);
      rs.push(data[p]); gs.push(data[p + 1]); bs.push(data[p + 2]);
     }
    }
    rs.sort((a, b) => a - b);
    gs.sort((a, b) => a - b);
    bs.sort((a, b) => a - b);
    const R = (rs[1] + rs[2]) / 2;
    const G = (gs[1] + gs[2]) / 2;
    const B = (bs[1] + bs[2]) / 2;
    const idx = r * 8 + c;
    const k = (r + c) & 1;
    cellR[idx] = R; cellG[idx] = G; cellB[idx] = B;
    sumR[k] += R; sumG[k] += G; sumB[k] += B;
    sqSum[k] += R * R + G * G + B * B;
   }
  }
  const mR0 = sumR[0] / 32, mG0 = sumG[0] / 32, mB0 = sumB[0] / 32;
  const mR1 = sumR[1] / 32, mG1 = sumG[1] / 32, mB1 = sumB[1] / 32;
  const dR = mR0 - mR1, dG = mG0 - mG1, dB = mB0 - mB1;
  const contrastVec = Math.hypot(dR, dG, dB);
  const contrast = contrastVec / Math.sqrt(3);
  if (contrast < 8) return -1e9;

  const var0 = Math.max(0, sqSum[0] / 32 - (mR0 * mR0 + mG0 * mG0 + mB0 * mB0)) / 3;
  const var1 = Math.max(0, sqSum[1] / 32 - (mR1 * mR1 + mG1 * mG1 + mB1 * mB1)) / 3;
  const noise = Math.sqrt((var0 + var1) / 2);

  // Measure consistent checkerboard parity alternation along the color-contrast axis.
  const uR = dR / contrastVec, uG = dG / contrastVec, uB = dB / contrastVec;
  let consistent = 0, totalPairs = 0;
  for (let r = 0; r < 8; r++) {
   for (let c = 0; c < 8; c++) {
    const idx = r * 8 + c;
    const expected = ((r + c) & 1) === 0 ? 1 : -1;
    if (c < 7) {
     totalPairs++;
     const proj = (cellR[idx] - cellR[idx + 1]) * uR + (cellG[idx] - cellG[idx + 1]) * uG + (cellB[idx] - cellB[idx + 1]) * uB;
     if (proj * expected > 3) consistent++;
    }
    if (r < 7) {
     totalPairs++;
     const proj = (cellR[idx] - cellR[idx + 8]) * uR + (cellG[idx] - cellG[idx + 8]) * uG + (cellB[idx] - cellB[idx + 8]) * uB;
     if (proj * expected > 3) consistent++;
    }
   }
  }
  const consistency = consistent / totalPairs;

  // Measure color transitions across the 7 internal vertical and 7 internal horizontal grid lines.
  let edge = 0;
  for (let k = 1; k < 8; k++) {
   for (let j = 0; j < 8; j++) {
    for (const off of [0.16, 0.84]) {
     const vx = x + k * s / 8, vy = y + (j + off) * s / 8;
     edge += colorDiff(vx - 1, vy, vx + 1, vy);
     const hx = x + (j + off) * s / 8, hy = y + k * s / 8;
     edge += colorDiff(hx, hy - 1, hx, hy + 1);
    }
   }
  }
  const meanEdge = edge / 224;
  return (contrast - 1.55 * noise + 0.65 * meanEdge) * (0.35 + 0.65 * consistency);
 }

 const sizes = [];
 const minSize = Math.min(min, Math.max(64, Math.floor(min * 0.25)));
 for (let s = minSize; s < min * 0.995; s *= 1.075) sizes.push(s);
 sizes.push(min);

 let best = [];
 function add(x, y, s) {
  if (s < 64 || s > min + 1e-6) return;
  const cs = Math.min(s, min);
  const cx = Math.max(0, Math.min(W - cs, x));
  const cy = Math.max(0, Math.min(H - cs, y));
  if (Math.abs(cx - x) > 1.5 || Math.abs(cy - y) > 1.5) return;
  const q = { x: cx, y: cy, s: cs, score: score(cx, cy, cs) };
  best.push(q);
  best.sort((a, b) => b.score - a.score);
  if (best.length > 14) best.pop();
 }

 for (const s of sizes) {
  const step = Math.max(3, s / 26);
  const maxY = Math.max(0, H - s);
  const maxX = Math.max(0, W - s);
  const ys = [];
  for (let y = 0; y < maxY - 0.5; y += step) ys.push(y);
  ys.push(maxY);
  const xs = [];
  for (let x = 0; x < maxX - 0.5; x += step) xs.push(x);
  xs.push(maxX);
  for (const y of ys) for (const x of xs) add(x, y, s);
 }

 const seeds = best.slice();
 best = [];
 for (const q of seeds) {
  const dsStep = Math.max(1, q.s / 110);
  const dxyStep = Math.max(1, q.s / 110);
  for (let ds = -q.s * 0.045; ds <= q.s * 0.045 + 1e-6; ds += dsStep) {
   for (let dy = -q.s / 24; dy <= q.s / 24 + 1e-6; dy += dxyStep) {
    for (let dx = -q.s / 24; dx <= q.s / 24 + 1e-6; dx += dxyStep) {
     add(q.x + dx, q.y + dy, q.s + ds);
    }
   }
  }
 }
 const top = best[0];
 return top && top.score > 12 ? top : null;
}
if (typeof module !== 'undefined') module.exports = detectBoard;
