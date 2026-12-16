import Foundation
import CoreGraphics
import UIKit

/// Renders crisp 512x512 chess boards (board only, no chrome) and exact 7-vertex move arrows.
public enum BoardRenderer {
    public static let lightSquare = UIColor(red: 228/255, green: 223/255, blue: 204/255, alpha: 1)
    public static let darkSquare = UIColor(red: 114/255, green: 148/255, blue: 135/255, alpha: 1)
    public static let markTint = UIColor(red: 1.0, green: 179/255, blue: 67/255, alpha: 0.34)
    public static let arrowFill = UIColor(red: 1.0, green: 179/255, blue: 67/255, alpha: 0.92)
    public static let arrowStroke = UIColor(red: 16/255, green: 20/255, blue: 22/255, alpha: 0.80)

    public static func squareCenter(_ sq: String, size: CGFloat, flipped: Bool) -> CGPoint? {
        guard sq.count >= 2 else { return nil }
        let chars = Array(sq)
        guard let fAscii = chars[0].asciiValue, let rNum = Int(String(chars[1])) else { return nil }
        let file = Int(fAscii) - 97
        let rank = 8 - rNum
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        let col = flipped ? 7 - file : file
        let row = flipped ? 7 - rank : rank
        let step = size / 8.0
        return CGPoint(x: (CGFloat(col) + 0.5) * step, y: (CGFloat(row) + 0.5) * step)
    }

    public static func drawMoveArrow(in ctx: CGContext, move: String, size: CGFloat, flipped: Bool) {
        guard move.count >= 4 else { return }
        let fromSq = String(move.prefix(2))
        let toSq = String(move.dropFirst(2).prefix(2))
        guard let p1 = squareCenter(fromSq, size: size, flipped: flipped),
              let p2 = squareCenter(toSq, size: size, flipped: flipped) else { return }

        let dx = p2.x - p1.x, dy = p2.y - p1.y
        let dist = hypot(dx, dy)
        guard dist >= 1 else { return }
        let ux = dx / dist, uy = dy / dist
        let px = -uy, py = ux
        let sq = size / 8.0
        let startOff = sq * 0.08
        let shaftHalfW = sq * 0.115
        let headLen = min(sq * 0.44, dist * 0.46)
        let headHalfW = sq * 0.26

        let sx = p1.x + ux * startOff, sy = p1.y + uy * startOff
        let bx = p2.x - ux * headLen, by = p2.y - uy * headLen

        let pts: [CGPoint] = [
            CGPoint(x: sx + px * shaftHalfW, y: sy + py * shaftHalfW),
            CGPoint(x: bx + px * shaftHalfW, y: by + py * shaftHalfW),
            CGPoint(x: bx + px * headHalfW, y: by + py * headHalfW),
            p2,
            CGPoint(x: bx - px * headHalfW, y: by - py * headHalfW),
            CGPoint(x: bx - px * shaftHalfW, y: by - py * shaftHalfW),
            CGPoint(x: sx - px * shaftHalfW, y: sy - py * shaftHalfW)
        ]

        ctx.saveGState()
        ctx.beginPath()
        ctx.move(to: pts[0])
        for pt in pts.dropFirst() { ctx.addLine(to: pt) }
        ctx.closePath()
        ctx.setFillColor(arrowFill.cgColor)
        ctx.setStrokeColor(arrowStroke.cgColor)
        ctx.setLineWidth(max(2.0, sq * 0.055))
        ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    public static func renderBoardOnlyImage(
        liveBoard: CGImage?,
        fen: String,
        flipped: Bool,
        move: String,
        size: Int = 512
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        return renderer.image { uictx in
            let ctx = uictx.cgContext
            let sz = CGFloat(size)
            if let live = liveBoard {
                UIImage(cgImage: live).draw(in: CGRect(x: 0, y: 0, width: sz, height: sz))
            } else {
                drawSyntheticBoard(in: ctx, fen: fen, size: sz, flipped: flipped, move: move)
            }
            if move.count >= 4 {
                drawMoveArrow(in: ctx, move: move, size: sz, flipped: flipped)
            }
        }
    }

    /// Compact 2:1 landscape PiP image (440x220): half the height on iPhone PiP so it sits cleanly
    /// above the chess board without covering squares, showing the mini live board + big move readout.
    public static func renderCompactPiPImage(
        liveBoard: CGImage?,
        fen: String,
        flipped: Bool,
        move: String,
        san: String
    ) -> UIImage {
        let w: CGFloat = 440
        let h: CGFloat = 220
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format)
        return renderer.image { uictx in
            let ctx = uictx.cgContext
            UIColor(red: 16/255, green: 20/255, blue: 22/255, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

            // Left half: live cropped board (or rendered board) + move arrow
            if let live = liveBoard {
                UIImage(cgImage: live).draw(in: CGRect(x: 0, y: 0, width: h, height: h))
            } else {
                drawSyntheticBoard(in: ctx, fen: fen, size: h, flipped: flipped, move: move)
            }
            if move.count >= 4 {
                drawMoveArrow(in: ctx, move: move, size: h, flipped: flipped)
            }

            // Right half: crisp move SAN + from -> to path
            let panelX = h + 14
            let panelW = w - h - 22
            let mint = UIColor(red: 169/255, green: 236/255, blue: 200/255, alpha: 1)
            let amber = UIColor(red: 1.0, green: 179/255, blue: 67/255, alpha: 1)

            let sanText = (san.isEmpty ? "—" : san) as NSString
            let sanFont = UIFont.systemFont(ofSize: 54, weight: .bold)
            let sanAttrs: [NSAttributedString.Key: Any] = [.font: sanFont, .foregroundColor: mint]
            let sanSize = sanText.size(withAttributes: sanAttrs)
            sanText.draw(
                at: CGPoint(x: panelX + max(0, (panelW - sanSize.width) / 2), y: 48),
                withAttributes: sanAttrs
            )

            let pathStr = move.count >= 4 ? "\(move.prefix(2)) → \(move.dropFirst(2))" : "Watching…"
            let pathText = pathStr as NSString
            let pathFont = UIFont.monospacedSystemFont(ofSize: 24, weight: .semibold)
            let pathAttrs: [NSAttributedString.Key: Any] = [.font: pathFont, .foregroundColor: amber]
            let pathSize = pathText.size(withAttributes: pathAttrs)
            pathText.draw(
                at: CGPoint(x: panelX + max(0, (panelW - pathSize.width) / 2), y: 128),
                withAttributes: pathAttrs
            )
        }
    }

    public static func drawSyntheticBoard(in ctx: CGContext, fen: String, size: CGFloat, flipped: Bool, move: String) {
        let board = MoveTracker.parseBoardPieces(fen)
        let sq = size / 8.0
        let fromSq = move.count >= 4 ? String(move.prefix(2)) : ""
        let toSq = move.count >= 4 ? String(move.dropFirst(2).prefix(2)) : ""
        let files = Array("abcdefgh")

        for j in 0..<64 {
            let i = flipped ? 63 - j : j
            let x = CGFloat(j % 8) * sq
            let y = CGFloat(j >> 3) * sq
            let rect = CGRect(x: x, y: y, width: sq, height: sq)
            let isDark = ((j + (j >> 3)) & 1) == 1
            ctx.setFillColor((isDark ? darkSquare : lightSquare).cgColor)
            ctx.fill(rect)

            let name = "\(files[i % 8])\(8 - (i >> 3))"
            if name == fromSq || name == toSq {
                ctx.setFillColor(markTint.cgColor)
                ctx.fill(rect)
            }

            let p = board[i]
            if p != "." {
                drawPieceToken(in: ctx, piece: p, rect: rect)
            }
        }
    }

    /// Draws unmistakable high-contrast white/black chess pieces (never emoji pawns).
    public static func drawPieceToken(in ctx: CGContext, piece: Character, rect: CGRect) {
        let isWhite = piece.isUppercase
        let inset = rect.insetBy(dx: rect.width * 0.12, dy: rect.height * 0.12)
        let fill: UIColor = isWhite ? .white : UIColor(red: 28/255, green: 34/255, blue: 38/255, alpha: 1)
        let stroke: UIColor = isWhite ? UIColor(red: 26/255, green: 32/255, blue: 36/255, alpha: 1) : UIColor(red: 232/255, green: 238/255, blue: 236/255, alpha: 1)
        let glyphMap: [Character: String] = [
            "k": "\u{265A}\u{FE0E}", "q": "\u{265B}\u{FE0E}", "r": "\u{265C}\u{FE0E}",
            "b": "\u{265D}\u{FE0E}", "n": "\u{265E}\u{FE0E}", "p": "\u{265F}\u{FE0E}"
        ]
        let lower = Character(piece.lowercased())
        let text = glyphMap[lower] ?? String(piece)

        ctx.saveGState()
        let disc = inset.insetBy(dx: inset.width * 0.04, dy: inset.height * 0.04)
        ctx.setFillColor(fill.withAlphaComponent(isWhite ? 0.96 : 0.94).cgColor)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(max(1.5, rect.width * 0.045))
        ctx.fillEllipse(in: disc)
        ctx.strokeEllipse(in: disc)

        let font = UIFont.systemFont(ofSize: rect.width * 0.56, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: stroke
        ]
        let ns = text as NSString
        let tSize = ns.size(withAttributes: attrs)
        let pt = CGPoint(x: rect.midX - tSize.width / 2, y: rect.midY - tSize.height / 2)
        ns.draw(at: pt, withAttributes: attrs)
        ctx.restoreGState()
    }
}
