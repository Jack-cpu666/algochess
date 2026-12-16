import Foundation
import CoreGraphics

/// Detects an 8x8 chess board in a screenshot using RGB color contrast, checkerboard alternation, and grid edges.
public enum BoardDetector {
    public struct Detection {
        public let crop: NormalizedCrop
        public let score: Double
    }

    public static func detect(in cgImage: CGImage) -> Detection? {
        let origW = cgImage.width
        let origH = cgImage.height
        guard origW >= 64, origH >= 64 else { return nil }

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
        let crop = NormalizedCrop(
            x: top.x / Double(W),
            y: top.y / Double(H),
            w: top.s / Double(W),
            h: top.s / Double(H)
        )
        return Detection(crop: crop, score: top.score)
    }
}
