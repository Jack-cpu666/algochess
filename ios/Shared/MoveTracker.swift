import Foundation
import CoreGraphics

public struct LegalMoveOption {
    public let uci: String
    public let nextFEN: String
    public let changes: [Int] // visual square indices 0..63
}

public enum MoveMatchResult {
    case idle
    case ambiguous(Int)
    case match(LegalMoveOption)
    case promotion([LegalMoveOption])
}

/// Highlight-invariant 64-square feature sampler and legal move matcher.
public enum MoveTracker {
    public static func parseBoardPieces(_ fen: String) -> [Character] {
        let placement = fen.split(separator: " ").first.map(String.init) ?? ""
        var out = [Character]()
        out.reserveCapacity(64)
        for ch in placement {
            if ch == "/" { continue }
            if let n = ch.wholeNumberValue, n >= 1 && n <= 8 {
                for _ in 0..<n { out.append(".") }
            } else {
                out.append(ch)
            }
        }
        while out.count < 64 { out.append(".") }
        return Array(out.prefix(64))
    }

    public static func buildOptions(fen: String, moves: [String: String], flipped: Bool) -> [LegalMoveOption] {
        let before = parseBoardPieces(fen)
        return moves.map { (uci, nextFen) in
            let after = parseBoardPieces(nextFen)
            var changes = [Int]()
            for i in 0..<64 where after[i] != before[i] {
                changes.append(flipped ? 63 - i : i)
            }
            return LegalMoveOption(uci: uci, nextFEN: nextFen, changes: changes)
        }
    }

    public static func sampleFeatures(from croppedBoard: CGImage) -> [[Float]]? {
        let S = 256
        var rgba = [UInt8](repeating: 0, count: S * S * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(croppedBoard, in: CGRect(x: 0, y: 0, width: S, height: S))

        @inline(__always)
        func median4(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
            var arr = [a, b, c, d]
            arr.sort()
            return (arr[1] + arr[2]) * 0.5
        }

        // Safe edge pixels avoiding top-left rank digits and bottom-right file letters.
        let edgePts = [2 * 256 + 29, 29 * 256 + 2, 1 * 256 + 16, 16 * 256 + 1]
        var result = [[Float]]()
        result.reserveCapacity(64)

        for i in 0..<64 {
            let o = 4 * ((i >> 3) * 8192 + (i % 8) * 32)
            let bR = median4(
                Float(rgba[o + 4 * edgePts[0]]), Float(rgba[o + 4 * edgePts[1]]),
                Float(rgba[o + 4 * edgePts[2]]), Float(rgba[o + 4 * edgePts[3]])
            )
            let bG = median4(
                Float(rgba[o + 4 * edgePts[0] + 1]), Float(rgba[o + 4 * edgePts[1] + 1]),
                Float(rgba[o + 4 * edgePts[2] + 1]), Float(rgba[o + 4 * edgePts[3] + 1])
            )
            let bB = median4(
                Float(rgba[o + 4 * edgePts[0] + 2]), Float(rgba[o + 4 * edgePts[1] + 2]),
                Float(rgba[o + 4 * edgePts[2] + 2]), Float(rgba[o + 4 * edgePts[3] + 2])
            )
            let bL = (bR + 2 * bG + bB) * 0.25

            var v = [Float]()
            v.reserveCapacity(169)
            var y = 4
            while y < 29 {
                var x = 4
                while x < 29 {
                    let t = o + 4 * (256 * y + x)
                    let R = Float(rgba[t]), G = Float(rgba[t + 1]), B = Float(rgba[t + 2])
                    let l = (R + 2 * G + B) * 0.25
                    let ldiff = l - bL
                    let cdiff = (abs(R - bR) + abs(G - bG) + abs(B - bB)) / 3.0
                    if abs(ldiff) < 22 && cdiff < 22 { v.append(0) }
                    else if l > 195 && cdiff >= 22 { v.append(1) }
                    else if l < 90 && cdiff >= 22 { v.append(-1) }
                    else { v.append(max(-1, min(1, ldiff / 140.0))) }
                    x += 2
                }
                y += 2
            }
            result.append(v)
        }
        return result
    }

    public static func match(baseline: [[Float]], now: [[Float]], options: [LegalMoveOption]) -> MoveMatchResult {
        guard baseline.count == 64, now.count == 64, !options.isEmpty else { return .idle }
        var delta = [Float](repeating: 0, count: 64)
        var changed = [Int]()
        for i in 0..<64 {
            let a = baseline[i], b = now[i]
            var sum: Float = 0
            for k in 0..<a.count { sum += abs(a[k] - b[k]) }
            let d = sum / Float(max(1, a.count))
            delta[i] = d
            if d > 0.095 { changed.append(i) }
        }

        let changedSet = Set(changed)
        let exact = options.filter { $0.changes.count == changed.count && $0.changes.allSatisfy { changedSet.contains($0) } }
        if exact.count == 1 { return .match(exact[0]) }
        if exact.count > 1 && exact.allSatisfy({ $0.uci.prefix(4) == exact[0].uci.prefix(4) }) {
            return .promotion(exact)
        }

        // Ranked-separation fallback for yellow last-move highlights or low-contrast themes.
        let order = (0..<64).sorted { delta[$0] > delta[$1] }
        let counts = Set(options.map(\.changes.count)).sorted(by: >)
        for k in counts where k >= 2 && k < 64 {
            let minTop = delta[order[k - 1]]
            let nextOther = delta[order[k]]
            if minTop < 0.075 { continue }
            if minTop < max(0.06, nextOther * 2.1) { continue }
            let topSet = Set(order.prefix(k))
            let cands = options.filter { $0.changes.count == k && $0.changes.allSatisfy { topSet.contains($0) } }
            if cands.count == 1 { return .match(cands[0]) }
            if cands.count > 1 && cands.allSatisfy({ $0.uci.prefix(4) == cands[0].uci.prefix(4) }) {
                return .promotion(cands)
            }
        }

        return changed.count >= 2 ? .ambiguous(changed.count) : .idle
    }
}
