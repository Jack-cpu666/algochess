import Foundation
import CoreGraphics
import UIKit

/// Renders an exact RoChess-style fake chess board (showing the detected pieces, square colors,
/// and move arrow) for the floating PiP pop-up so you can immediately see & debug what is detected.
public enum BoardRenderer {
    // Exact RoChess square colors (RGB 227,234,242 & 94,127,160)
    public static let lightSquare = UIColor(red: 227/255, green: 234/255, blue: 242/255, alpha: 1)
    public static let darkSquare = UIColor(red: 94/255, green: 127/255, blue: 160/255, alpha: 1)
    public static let lightLabelColor = UIColor(red: 72/255, green: 102/255, blue: 132/255, alpha: 0.9)
    public static let darkLabelColor = UIColor(red: 235/255, green: 241/255, blue: 247/255, alpha: 0.9)
    public static let markTint = UIColor(red: 1.0, green: 210/255, blue: 70/255, alpha: 0.44)
    public static let arrowFill = UIColor(red: 1.0, green: 179/255, blue: 67/255, alpha: 0.94)
    public static let arrowStroke = UIColor(red: 16/255, green: 20/255, blue: 22/255, alpha: 0.85)

    private static let pieceStems: [Character: String] = [
        "K": "white_king", "Q": "white_queen", "R": "white_rook",
        "B": "white_bishop", "N": "white_knight", "P": "white_pawn",
        "k": "black_king", "q": "black_queen", "r": "black_rook",
        "b": "black_bishop", "n": "black_knight", "p": "black_pawn"
    ]

    private static let pieceCache: [Character: UIImage] = {
        var dict: [Character: UIImage] = [:]
        for (sym, stem) in pieceStems {
            let url = Bundle.main.url(forResource: stem, withExtension: "png")
                ?? Bundle.main.url(forResource: stem, withExtension: "png", subdirectory: "pieces")
            if let url = url, let img = UIImage(contentsOfFile: url.path) {
                dict[sym] = img
            } else if let img = UIImage(named: stem) {
                dict[sym] = img
            }
        }
        return dict
    }()

    public static func pieceImage(for piece: Character) -> UIImage? {
        pieceCache[piece]
    }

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
        ctx.setLineWidth(max(1.8, sq * 0.055))
        ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    /// Square 1:1 PiP image: strictly the fake detected RoChess board + best move arrow.
    public static func renderBoardOnlyImage(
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
            drawSyntheticBoard(in: ctx, fen: fen, size: sz, flipped: flipped, move: move, showCoords: true)
            if move.count >= 4 {
                drawMoveArrow(in: ctx, move: move, size: sz, flipped: flipped)
            }
        }
    }

    /// Compact 2:1 landscape PiP image (440x220): half the height on iPhone PiP so it sits cleanly
    /// above the chess board, showing the fake detected RoChess board on the left + move & scan debug info on the right.
    public static func renderCompactPiPImage(
        fen: String,
        flipped: Bool,
        move: String,
        san: String,
        debugLabel: String = "",
        turnLabel: String = ""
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

            // Left half: exact fake RoChess board of detected pieces + move arrow
            drawSyntheticBoard(in: ctx, fen: fen, size: h, flipped: flipped, move: move, showCoords: false)
            if move.count >= 4 {
                drawMoveArrow(in: ctx, move: move, size: h, flipped: flipped)
            }

            // Right half: scan debug badge + big SAN + from -> to path + turn label
            let panelX = h + 10
            let panelW = w - h - 18
            let mint = UIColor(red: 169/255, green: 236/255, blue: 200/255, alpha: 1)
            let amber = UIColor(red: 1.0, green: 179/255, blue: 67/255, alpha: 1)
            let dim = UIColor(red: 170/255, green: 184/255, blue: 196/255, alpha: 1)

            if !debugLabel.isEmpty {
                let dbg = debugLabel as NSString
                let isWarning = debugLabel.contains("no ") || debugLabel.contains("0 pcs")
                let dbgFont = UIFont.monospacedSystemFont(ofSize: 15, weight: .semibold)
                let dbgAttrs: [NSAttributedString.Key: Any] = [
                    .font: dbgFont,
                    .foregroundColor: isWarning ? amber : dim
                ]
                let dbgSize = dbg.size(withAttributes: dbgAttrs)
                dbg.draw(
                    at: CGPoint(x: panelX + max(0, (panelW - dbgSize.width) / 2), y: 14),
                    withAttributes: dbgAttrs
                )
            }

            let sanText = (san.isEmpty ? "—" : san) as NSString
            let isWait = (san == "Wait")
            let sanFont = UIFont.systemFont(ofSize: isWait ? 42 : 52, weight: .bold)
            let sanAttrs: [NSAttributedString.Key: Any] = [.font: sanFont, .foregroundColor: isWait ? dim : mint]
            let sanSize = sanText.size(withAttributes: sanAttrs)
            sanText.draw(
                at: CGPoint(x: panelX + max(0, (panelW - sanSize.width) / 2), y: isWait ? 52 : 46),
                withAttributes: sanAttrs
            )

            let pathStr: String
            if move.count >= 4 {
                pathStr = "\(move.prefix(2)) → \(move.dropFirst(2))"
            } else if san == "Wait" {
                pathStr = "Opponent turn"
            } else {
                pathStr = "Watching…"
            }
            let pathText = pathStr as NSString
            let pathFont = UIFont.monospacedSystemFont(ofSize: move.count >= 4 ? 24 : 20, weight: .semibold)
            let pathAttrs: [NSAttributedString.Key: Any] = [.font: pathFont, .foregroundColor: san == "Wait" ? dim : amber]
            let pathSize = pathText.size(withAttributes: pathAttrs)
            pathText.draw(
                at: CGPoint(x: panelX + max(0, (panelW - pathSize.width) / 2), y: 122),
                withAttributes: pathAttrs
            )

            if !turnLabel.isEmpty {
                let tText = turnLabel as NSString
                let tFont = UIFont.systemFont(ofSize: 16, weight: .medium)
                let tAttrs: [NSAttributedString.Key: Any] = [.font: tFont, .foregroundColor: dim]
                let tSize = tText.size(withAttributes: tAttrs)
                tText.draw(
                    at: CGPoint(x: panelX + max(0, (panelW - tSize.width) / 2), y: 174),
                    withAttributes: tAttrs
                )
            }
        }
    }

    public static func drawSyntheticBoard(
        in ctx: CGContext,
        fen: String,
        size: CGFloat,
        flipped: Bool,
        move: String,
        showCoords: Bool = true
    ) {
        let board = MoveTracker.parseBoardPieces(fen)
        let sq = size / 8.0
        let fromSq = move.count >= 4 ? String(move.prefix(2)) : ""
        let toSq = move.count >= 4 ? String(move.dropFirst(2).prefix(2)) : ""
        let files = Array("abcdefgh")

        for j in 0..<64 {
            let i = flipped ? 63 - j : j
            let col = j % 8
            let row = j >> 3
            let x = CGFloat(col) * sq
            let y = CGFloat(row) * sq
            let rect = CGRect(x: x, y: y, width: sq, height: sq)
            let isDark = ((row + col) & 1) == 1
            ctx.setFillColor((isDark ? darkSquare : lightSquare).cgColor)
            ctx.fill(rect)

            let name = "\(files[i % 8])\(8 - (i >> 3))"
            if name == fromSq || name == toSq {
                ctx.setFillColor(markTint.cgColor)
                ctx.fill(rect)
            }

            if showCoords {
                let lblFont = UIFont.monospacedSystemFont(ofSize: max(8, sq * 0.2), weight: .bold)
                let lblColor = isDark ? darkLabelColor : lightLabelColor
                let lblAttrs: [NSAttributedString.Key: Any] = [.font: lblFont, .foregroundColor: lblColor]
                if col == 0 {
                    ("\(8 - (i >> 3))" as NSString).draw(at: CGPoint(x: x + 2, y: y + 1), withAttributes: lblAttrs)
                }
                if row == 7 {
                    let fStr = String(files[i % 8]) as NSString
                    let fSize = fStr.size(withAttributes: lblAttrs)
                    fStr.draw(at: CGPoint(x: x + sq - fSize.width - 2, y: y + sq - fSize.height - 1), withAttributes: lblAttrs)
                }
            }

            let p = board[i]
            if p != "." {
                drawPieceSprite(in: ctx, piece: p, rect: rect)
            }
        }
    }

    /// Draws the exact RoChess transparent piece sprite scaled proportionally to a 66x66 RoChess square.
    public static func drawPieceSprite(in ctx: CGContext, piece: Character, rect: CGRect) {
        if let img = pieceImage(for: piece) {
            let refScale = rect.width / 66.0
            let drawW = min(rect.width * 0.94, img.size.width * refScale)
            let drawH = min(rect.height * 0.96, img.size.height * refScale)
            let drawRect = CGRect(
                x: rect.midX - drawW * 0.5,
                y: rect.midY - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            img.draw(in: drawRect)
            return
        }
        drawPieceToken(in: ctx, piece: piece, rect: rect)
    }

    /// Fallback high-contrast piece badge if sprites are unavailable.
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
