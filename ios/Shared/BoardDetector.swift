import Foundation
import CoreGraphics

/// Detects an 8x8 chess board in a screenshot.
/// First runs the exact RoChess square-color finder + grid-edge refinement (from detector.py),
/// then falls back to a generic RGB checkerboard detector for other chess apps.
public enum BoardDetector {
    public struct Detection {
        public let crop: NormalizedCrop
        public let score: Double
    }

    // Exact RoChess default square RGB (converted from detector.py BGR [242,234,227] & [160,127,94])
    private static let roLight: (Double, Double, Double) = (227.0, 234.0, 242.0)
    private static let roDark: (Double, Double, Double) = (94.0, 127.0, 160.0)

    @inline(__always)
    private static func distSq(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ ref: (Double, Double, Double)) -> Double {
        let dr = Double(r) - ref.0
        let dg = Double(g) - ref.1
        let db = Double(b) - ref.2
        return dr * dr + dg * dg + db * db
    }

    /// Snaps a rough bounding box tightly onto the exact 8x8 square grid edges (matches detector.py _refine_grid_bounds).
    /// Works on RoChess first, and also snaps any 2-color chessboard (Chess.com, Lichess, etc.) to exact pixel edges.
    public static func refineRoChessCrop(_ crop: NormalizedCrop, in cgImage: CGImage) -> NormalizedCrop {
        if let snapped = refineCropWithColors(crop, in: cgImage, light: roLight, dark: roDark, tol: 46.0) {
            return snapped
        }
        // Fallback for Chess.com / Lichess / custom themes: measure median light & dark colors inside the crop!
        if let (c0, c1) = measureBoardSquareColors(crop, in: cgImage),
           let snapped = refineCropWithColors(crop, in: cgImage, light: c0, dark: c1, tol: 36.0) {
            return snapped
        }
        return crop
    }

    private static func measureBoardSquareColors(
        _ crop: NormalizedCrop,
        in cgImage: CGImage
    ) -> ((Double, Double, Double), (Double, Double, Double))? {
        let origW = cgImage.width
        let origH = cgImage.height
        let rect = crop.pixelRect(width: origW, height: origH)
        guard rect.width >= 48, rect.height >= 48,
              let sub = cgImage.cropping(to: rect) else { return nil }
        let sz = 128
        var rgba = [UInt8](repeating: 0, count: sz * sz * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: sz,
            height: sz,
            bitsPerComponent: 8,
            bytesPerRow: sz * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: sz, height: sz))

        var r0 = [Double](), g0 = [Double](), b0 = [Double]()
        var r1 = [Double](), g1 = [Double](), b1 = [Double]()
        let cell = Double(sz) / 8.0
        for row in 0..<8 {
            for col in 0..<8 {
                let x = min(sz - 1, max(0, Int(((Double(col) + 0.18) * cell).rounded())))
                let y = min(sz - 1, max(0, Int(((Double(row) + 0.18) * cell).rounded())))
                let p = (y * sz + x) * 4
                let r = Double(rgba[p]), g = Double(rgba[p + 1]), b = Double(rgba[p + 2])
                if ((row + col) & 1) == 0 {
                    r0.append(r); g0.append(g); b0.append(b)
                } else {
                    r1.append(r); g1.append(g); b1.append(b)
                }
            }
        }
        r0.sort(); g0.sort(); b0.sort()
        r1.sort(); g1.sort(); b1.sort()
        let m0 = (r0[r0.count / 2], g0[g0.count / 2], b0[b0.count / 2])
        let m1 = (r1[r1.count / 2], g1[g1.count / 2], b1[b1.count / 2])
        let dr = m0.0 - m1.0, dg = m0.1 - m1.1, db = m0.2 - m1.2
        guard sqrt(dr * dr + dg * dg + db * db) >= 24.0 else { return nil }
        return (m0, m1)
    }

    private static func refineCropWithColors(
        _ crop: NormalizedCrop,
        in cgImage: CGImage,
        light: (Double, Double, Double),
        dark: (Double, Double, Double),
        tol: Double
    ) -> NormalizedCrop? {
        let origW = cgImage.width
        let origH = cgImage.height
        guard origW >= 64, origH >= 64 else { return nil }

        let candRect = crop.pixelRect(width: origW, height: origH)
        let candX = Int(candRect.origin.x.rounded())
        let candY = Int(candRect.origin.y.rounded())
        let candW = Int(candRect.size.width.rounded())
        let candH = Int(candRect.size.height.rounded())
        guard candW >= 48, candH >= 48 else { return nil }

        let pad = max(10, Int(0.06 * Double(max(candW, candH))))
        let rx0 = max(0, candX - pad)
        let ry0 = max(0, candY - pad)
        let rx1 = min(origW, candX + candW + pad)
        let ry1 = min(origH, candY + candH + pad)
        let roiW = rx1 - rx0
        let roiH = ry1 - ry0
        guard roiW >= 48, roiH >= 48,
              let roiCG = cgImage.cropping(to: CGRect(x: rx0, y: ry0, width: roiW, height: roiH)) else {
            return nil
        }

        let scale = min(1.0, 520.0 / Double(max(roiW, roiH)))
        let W = max(48, Int((Double(roiW) * scale).rounded()))
        let H = max(48, Int((Double(roiH) * scale).rounded()))

        var rgba = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: W,
            height: H,
            bitsPerComponent: 8,
            bytesPerRow: W * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(roiCG, in: CGRect(x: 0, y: 0, width: W, height: H))

        let tolSq = tol * tol
        var rowCounts = [Int](repeating: 0, count: H)
        var colCounts = [Int](repeating: 0, count: W)
        var lightCount = 0
        var darkCount = 0

        for y in 0..<H {
            let rowBase = y * W * 4
            var rc = 0
            for x in 0..<W {
                let p = rowBase + x * 4
                let r = rgba[p], g = rgba[p + 1], b = rgba[p + 2]
                let isL = distSq(r, g, b, light) < tolSq
                let isD = !isL && (distSq(r, g, b, dark) < tolSq)
                if isL || isD {
                    rc += 1
                    colCounts[x] += 1
                    if isL { lightCount += 1 } else { darkCount += 1 }
                }
            }
            rowCounts[y] = rc
        }

        let totalPx = Double(W * H)
        guard Double(lightCount) / totalPx >= 0.08, Double(darkCount) / totalPx >= 0.08 else {
            return nil
        }

        let rowThresh = Int((Double(W) * 0.35).rounded())
        let colThresh = Int((Double(H) * 0.35).rounded())
        var firstY = -1, lastY = -1, validRows = 0
        for y in 0..<H where rowCounts[y] > rowThresh {
            if firstY < 0 { firstY = y }
            lastY = y
            validRows += 1
        }
        var firstX = -1, lastX = -1, validCols = 0
        for x in 0..<W where colCounts[x] > colThresh {
            if firstX < 0 { firstX = x }
            lastX = x
            validCols += 1
        }

        let minSpan = max(36, Int(Double(min(W, H)) * 0.45))
        guard validRows >= minSpan, validCols >= minSpan,
              firstX >= 0, lastX > firstX, firstY >= 0, lastY > firstY else {
            return nil
        }

        var rw = Double(lastX - firstX + 1) / scale
        var rh = Double(lastY - firstY + 1) / scale
        let aspect = rw / max(1.0, rh)
        guard aspect >= 0.88 && aspect <= 1.14 else { return nil }
        guard rw >= Double(candW) * 0.60 && rh >= Double(candH) * 0.60 else { return nil }

        let x0 = Double(rx0) + Double(firstX) / scale
        let y0 = Double(ry0) + Double(firstY) / scale
        if abs(rw - rh) <= 5.0 {
            let side = (rw + rh) * 0.5
            rw = side
            rh = side
        }

        return NormalizedCrop(
            x: x0 / Double(origW),
            y: y0 / Double(origH),
            w: rw / Double(origW),
            h: rh / Double(origH)
        )
    }

    /// Exact port of detector.py find_board_bbox for RoChess boards.
    private static func findRoChessBoard(in cgImage: CGImage) -> Detection? {
        let origW = cgImage.width
        let origH = cgImage.height
        let scale = min(1.0, 480.0 / Double(max(origW, origH)))
        let W = max(64, Int((Double(origW) * scale).rounded()))
        let H = max(64, Int((Double(origH) * scale).rounded()))

        var rgba = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: W,
            height: H,
            bitsPerComponent: 8,
            bytesPerRow: W * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: W, height: H))

        let tolSq = 42.0 * 42.0
        var mask = [UInt8](repeating: 0, count: W * H)
        var lightMask = [UInt8](repeating: 0, count: W * H)
        var darkMask = [UInt8](repeating: 0, count: W * H)

        for i in 0..<(W * H) {
            let p = i * 4
            let r = rgba[p], g = rgba[p + 1], b = rgba[p + 2]
            if distSq(r, g, b, roLight) < tolSq {
                mask[i] = 1
                lightMask[i] = 1
            } else if distSq(r, g, b, roDark) < tolSq {
                mask[i] = 1
                darkMask[i] = 1
            }
        }

        // Fast separable morphological close (dilate then erode) to bridge pieces inside the board.
        let rad = max(2, Int((5.0 * scale).rounded()))
        func morphPass(_ src: [UInt8], dilate: Bool) -> [UInt8] {
            var tmp = [UInt8](repeating: 0, count: W * H)
            var dst = [UInt8](repeating: 0, count: W * H)
            let target: UInt8 = dilate ? 1 : 0
            let fill: UInt8 = dilate ? 1 : 0
            let fallback: UInt8 = dilate ? 0 : 1

            for y in 0..<H {
                let row = y * W
                for x in 0..<W {
                    let x0 = max(0, x - rad), x1 = min(W - 1, x + rad)
                    var hit = false
                    for xx in x0...x1 {
                        if src[row + xx] == target { hit = true; break }
                    }
                    tmp[row + x] = hit ? fill : fallback
                }
            }
            for y in 0..<H {
                let y0 = max(0, y - rad), y1 = min(H - 1, y + rad)
                for x in 0..<W {
                    var hit = false
                    for yy in y0...y1 {
                        if tmp[yy * W + x] == target { hit = true; break }
                    }
                    dst[y * W + x] = hit ? fill : fallback
                }
            }
            return dst
        }

        let closed = morphPass(morphPass(mask, dilate: true), dilate: false)

        // Connected components (4-connected iterative flood fill)
        var visited = [UInt8](repeating: 0, count: W * H)
        var queue = [Int]()
        queue.reserveCapacity(4096)

        let minSide = max(48, Int(Double(min(W, H)) * 0.25))
        var bestScore = -1.0
        var bestRect: CGRect?

        for start in 0..<(W * H) {
            if closed[start] == 0 || visited[start] != 0 { continue }
            visited[start] = 1
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            var head = 0
            var minX = start % W, maxX = minX
            var minY = start / W, maxY = minY
            var area = 0

            while head < queue.count {
                let cur = queue[head]
                head += 1
                area += 1
                let cx = cur % W, cy = cur / W
                if cx < minX { minX = cx }
                if cx > maxX { maxX = cx }
                if cy < minY { minY = cy }
                if cy > maxY { maxY = cy }

                if cx > 0 {
                    let n = cur - 1
                    if closed[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if cx + 1 < W {
                    let n = cur + 1
                    if closed[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if cy > 0 {
                    let n = cur - W
                    if closed[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if cy + 1 < H {
                    let n = cur + W
                    if closed[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
            }

            let bw = maxX - minX + 1
            let bh = maxY - minY + 1
            if bw < minSide || bh < minSide { continue }
            let aspect = Double(bw) / Double(bh)
            if aspect < 0.88 || aspect > 1.12 { continue }
            let boxArea = Double(bw * bh)
            if Double(area) / boxArea < 0.65 { continue }

            var subL = 0, subD = 0
            for yy in minY...maxY {
                let row = yy * W
                for xx in minX...maxX {
                    subL += Int(lightMask[row + xx])
                    subD += Int(darkMask[row + xx])
                }
            }
            if Double(subL) / boxArea < 0.14 || Double(subD) / boxArea < 0.14 { continue }

            let score = Double(area) * (1.0 - abs(1.0 - aspect))
            if score > bestScore {
                bestScore = score
                bestRect = CGRect(
                    x: Double(minX) / Double(W),
                    y: Double(minY) / Double(H),
                    width: Double(bw) / Double(W),
                    height: Double(bh) / Double(H)
                )
            }
        }

        guard let r = bestRect else { return nil }
        let rough = NormalizedCrop(x: r.origin.x, y: r.origin.y, w: r.size.width, h: r.size.height)
        let refined = refineRoChessCrop(rough, in: cgImage)
        return Detection(crop: refined, score: bestScore)
    }

    public static func detect(in cgImage: CGImage) -> Detection? {
        let origW = cgImage.width
        let origH = cgImage.height
        guard origW >= 64, origH >= 64 else { return nil }

        // 1. Try exact RoChess square-color detection + pixel-edge grid refinement first!
        if let ro = findRoChessBoard(in: cgImage) {
            return ro
        }

        // 2. Fallback: generic RGB checkerboard detector for Chess.com, Lichess, and custom themes.
        let scale = min(1.0, 320.0 / Double(max(origW, origH)))
        let W = max(64, Int((Double(origW) * scale).rounded()))
        let H = max(64, Int((Double(origH) * scale).rounded()))
        let minDim = min(W, H)

        var rgba = [UInt8](repeating: 0, count: W * H * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: W,
            height: H,
            bitsPerComponent: 8,
            bytesPerRow: W * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: W, height: H))

        @inline(__always)
        func pix(_ x: Double, _ y: Double) -> Int {
            let cx = max(0, min(W - 1, Int(x)))
            let cy = max(0, min(H - 1, Int(y)))
            return (cy * W + cx) * 4
        }

        @inline(__always)
        func colorDiff(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
            let a = pix(x1, y1), b = pix(x2, y2)
            let dr = Double(rgba[a]) - Double(rgba[b])
            let dg = Double(rgba[a + 1]) - Double(rgba[b + 1])
            let db = Double(rgba[a + 2]) - Double(rgba[b + 2])
            return sqrt(dr * dr + dg * dg + db * db) / 1.7320508
        }

        func score(_ x: Double, _ y: Double, _ s: Double) -> Double {
            var sumR = (0.0, 0.0), sumG = (0.0, 0.0), sumB = (0.0, 0.0)
            var sqSum = (0.0, 0.0)
            var cellR = [Double](repeating: 0, count: 64)
            var cellG = [Double](repeating: 0, count: 64)
            var cellB = [Double](repeating: 0, count: 64)

            let offsets: [Double] = [0.16, 0.84]
            for r in 0..<8 {
                for c in 0..<8 {
                    var rs = [Double](), gs = [Double](), bs = [Double]()
                    rs.reserveCapacity(4); gs.reserveCapacity(4); bs.reserveCapacity(4)
                    for dy in offsets {
                        for dx in offsets {
                            let p = pix(x + (Double(c) + dx) * s / 8.0, y + (Double(r) + dy) * s / 8.0)
                            rs.append(Double(rgba[p]))
                            gs.append(Double(rgba[p + 1]))
                            bs.append(Double(rgba[p + 2]))
                        }
                    }
                    rs.sort(); gs.sort(); bs.sort()
                    let R = (rs[1] + rs[2]) * 0.5
                    let G = (gs[1] + gs[2]) * 0.5
                    let B = (bs[1] + bs[2]) * 0.5
                    let idx = r * 8 + c
                    cellR[idx] = R; cellG[idx] = G; cellB[idx] = B
                    if ((r + c) & 1) == 0 {
                        sumR.0 += R; sumG.0 += G; sumB.0 += B
                        sqSum.0 += R * R + G * G + B * B
                    } else {
                        sumR.1 += R; sumG.1 += G; sumB.1 += B
                        sqSum.1 += R * R + G * G + B * B
                    }
                }
            }

            let mR0 = sumR.0 / 32.0, mG0 = sumG.0 / 32.0, mB0 = sumB.0 / 32.0
            let mR1 = sumR.1 / 32.0, mG1 = sumG.1 / 32.0, mB1 = sumB.1 / 32.0
            let dR = mR0 - mR1, dG = mG0 - mG1, dB = mB0 - mB1
            let contrastVec = sqrt(dR * dR + dG * dG + dB * dB)
            let contrast = contrastVec / 1.7320508
            if contrast < 8.0 { return -1e9 }

            let var0 = max(0.0, sqSum.0 / 32.0 - (mR0 * mR0 + mG0 * mG0 + mB0 * mB0)) / 3.0
            let var1 = max(0.0, sqSum.1 / 32.0 - (mR1 * mR1 + mG1 * mG1 + mB1 * mB1)) / 3.0
            let noise = sqrt((var0 + var1) * 0.5)

            let uR = dR / contrastVec, uG = dG / contrastVec, uB = dB / contrastVec
            var consistent = 0, totalPairs = 0
            for r in 0..<8 {
                for c in 0..<8 {
                    let idx = r * 8 + c
                    let expected = ((r + c) & 1) == 0 ? 1.0 : -1.0
                    if c < 7 {
                        totalPairs += 1
                        let proj = (cellR[idx] - cellR[idx + 1]) * uR + (cellG[idx] - cellG[idx + 1]) * uG + (cellB[idx] - cellB[idx + 1]) * uB
                        if proj * expected > 3.0 { consistent += 1 }
                    }
                    if r < 7 {
                        totalPairs += 1
                        let proj = (cellR[idx] - cellR[idx + 8]) * uR + (cellG[idx] - cellG[idx + 8]) * uG + (cellB[idx] - cellB[idx + 8]) * uB
                        if proj * expected > 3.0 { consistent += 1 }
                    }
                }
            }
            let consistency = Double(consistent) / Double(totalPairs)

            var edge = 0.0
            for k in 1..<8 {
                for j in 0..<8 {
                    for off in offsets {
                        let vx = x + Double(k) * s / 8.0, vy = y + (Double(j) + off) * s / 8.0
                        edge += colorDiff(vx - 1, vy, vx + 1, vy)
                        let hx = x + (Double(j) + off) * s / 8.0, hy = y + Double(k) * s / 8.0
                        edge += colorDiff(hx, hy - 1, hx, hy + 1)
                    }
                }
            }
            let meanEdge = edge / 224.0
            return (contrast - 1.55 * noise + 0.65 * meanEdge) * (0.35 + 0.65 * consistency)
        }

        struct Cand { var x, y, s, score: Double }
        var best = [Cand]()

        func add(_ x: Double, _ y: Double, _ s: Double) {
            let dMin = Double(minDim)
            if s < 64 || s > dMin + 1e-6 { return }
            let cs = min(s, dMin)
            let cx = max(0, min(Double(W) - cs, x))
            let cy = max(0, min(Double(H) - cs, y))
            if abs(cx - x) > 1.5 || abs(cy - y) > 1.5 { return }
            let q = Cand(x: cx, y: cy, s: cs, score: score(cx, cy, cs))
            best.append(q)
            best.sort { $0.score > $1.score }
            if best.count > 10 { best.removeLast() }
        }

        var sizes = [Double]()
        var s = Double(min(minDim, max(64, Int(Double(minDim) * 0.28))))
        while s < Double(minDim) * 0.995 {
            sizes.append(s)
            s *= 1.08
        }
        sizes.append(Double(minDim))

        for sz in sizes {
            let step = max(3.0, sz / 24.0)
            let maxY = max(0.0, Double(H) - sz)
            let maxX = max(0.0, Double(W) - sz)
            var ys = [Double]()
            var y = 0.0
            while y < maxY - 0.5 { ys.append(y); y += step }
            ys.append(maxY)
            var xs = [Double]()
            var x = 0.0
            while x < maxX - 0.5 { xs.append(x); x += step }
            xs.append(maxX)
            for yy in ys { for xx in xs { add(xx, yy, sz) } }
        }

        let seeds = best
        best.removeAll()
        for q in seeds {
            let dsStep = max(1.0, q.s / 90.0)
            let dxyStep = max(1.0, q.s / 90.0)
            var ds = -q.s * 0.045
            while ds <= q.s * 0.045 + 1e-6 {
                var dy = -q.s / 24.0
                while dy <= q.s / 24.0 + 1e-6 {
                    var dx = -q.s / 24.0
                    while dx <= q.s / 24.0 + 1e-6 {
                        add(q.x + dx, q.y + dy, q.s + ds)
                        dx += dxyStep
                    }
                    dy += dxyStep
                }
                ds += dsStep
            }
        }

        guard let top = best.first, top.score > 12.0 else { return nil }
        let rough = NormalizedCrop(
            x: top.x / Double(W),
            y: top.y / Double(H),
            w: top.s / Double(W),
            h: top.s / Double(H)
        )
        let refined = refineRoChessCrop(rough, in: cgImage)
        return Detection(crop: refined, score: top.score)
    }
}
