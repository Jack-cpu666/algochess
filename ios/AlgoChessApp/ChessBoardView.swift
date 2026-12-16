import SwiftUI

struct ChessBoardView: View {
    let fen: String
    let flipped: Bool
    let bestMove: String
    let selectedSquare: String
    let legalTargets: Set<String>
    let onTapSquare: (String) -> Void

    private let files = Array("abcdefgh")

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let sq = size / 8.0
            let board = MoveTracker.parseBoardPieces(fen)
            let fromSq = bestMove.count >= 4 ? String(bestMove.prefix(2)) : ""
            let toSq = bestMove.count >= 4 ? String(bestMove.dropFirst(2).prefix(2)) : ""

            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<8, id: \.self) { col in
                                let j = row * 8 + col
                                let i = flipped ? 63 - j : j
                                let name = "\(files[i % 8])\(8 - (i >> 3))"
                                let isDark = ((row + col) & 1) == 1
                                let piece = board[i]

                                ZStack {
                                    // Exact RoChess square colors (RGB 227,234,242 & 94,127,160)
                                    Rectangle()
                                        .fill(isDark
                                              ? Color(red: 94/255, green: 127/255, blue: 160/255)
                                              : Color(red: 227/255, green: 234/255, blue: 242/255))

                                    if name == fromSq || name == toSq {
                                        Rectangle()
                                            .fill(Color(red: 1, green: 210/255, blue: 70/255).opacity(0.42))
                                            .overlay(Rectangle().stroke(Color(red: 1, green: 179/255, blue: 67/255), lineWidth: 2))
                                    }

                                    if name == selectedSquare {
                                        Rectangle()
                                            .fill(Color(red: 169/255, green: 236/255, blue: 200/255).opacity(0.38))
                                            .overlay(Rectangle().stroke(Color(red: 169/255, green: 236/255, blue: 200/255), lineWidth: 2.5))
                                    }

                                    if piece != "." {
                                        PieceSpriteView(piece: piece, squareSize: sq)
                                    }

                                    if legalTargets.contains(name) {
                                        Circle()
                                            .fill(Color.black.opacity(0.32))
                                            .frame(width: sq * 0.28, height: sq * 0.28)
                                    }

                                    if col == 0 {
                                        Text("\(8 - (i >> 3))")
                                            .font(.system(size: max(8, sq * 0.2), weight: .bold, design: .monospaced))
                                            .foregroundColor(isDark ? Color(red: 235/255, green: 241/255, blue: 247/255) : Color(red: 72/255, green: 102/255, blue: 132/255))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                            .padding(2)
                                    }
                                    if row == 7 {
                                        Text("\(String(files[i % 8]))")
                                            .font(.system(size: max(8, sq * 0.2), weight: .bold, design: .monospaced))
                                            .foregroundColor(isDark ? Color(red: 235/255, green: 241/255, blue: 247/255) : Color(red: 72/255, green: 102/255, blue: 132/255))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                            .padding(2)
                                    }
                                }
                                .frame(width: sq, height: sq)
                                .contentShape(Rectangle())
                                .onTapGesture { onTapSquare(name) }
                            }
                        }
                    }
                }

                if bestMove.count >= 4 {
                    MoveArrowOverlay(move: bestMove, size: size, flipped: flipped)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct PieceSpriteView: View {
    let piece: Character
    let squareSize: CGFloat

    private static let glyphs: [Character: String] = [
        "k": "\u{265A}\u{FE0E}", "q": "\u{265B}\u{FE0E}", "r": "\u{265C}\u{FE0E}",
        "b": "\u{265D}\u{FE0E}", "n": "\u{265E}\u{FE0E}", "p": "\u{265F}\u{FE0E}"
    ]

    var body: some View {
        if let uiImg = BoardRenderer.pieceImage(for: piece) {
            let refScale = squareSize / 66.0
            let w = min(squareSize * 0.94, uiImg.size.width * refScale)
            let h = min(squareSize * 0.96, uiImg.size.height * refScale)
            Image(uiImage: uiImg)
                .resizable()
                .interpolation(.high)
                .frame(width: w, height: h)
        } else {
            let isWhite = piece.isUppercase
            let glyph = Self.glyphs[Character(piece.lowercased())] ?? String(piece)
            ZStack {
                Circle()
                    .fill(isWhite ? Color.white : Color(red: 28/255, green: 34/255, blue: 38/255))
                    .overlay(
                        Circle().stroke(
                            isWhite ? Color(red: 26/255, green: 32/255, blue: 36/255) : Color(red: 232/255, green: 238/255, blue: 236/255),
                            lineWidth: max(1.2, squareSize * 0.04)
                        )
                    )
                    .frame(width: squareSize * 0.78, height: squareSize * 0.78)
                Text(glyph)
                    .font(.system(size: squareSize * 0.54, weight: .bold))
                    .foregroundColor(isWhite ? Color(red: 26/255, green: 32/255, blue: 36/255) : Color(red: 232/255, green: 238/255, blue: 236/255))
            }
        }
    }
}

private struct MoveArrowOverlay: View {
    let move: String
    let size: CGFloat
    let flipped: Bool

    var body: some View {
        Canvas { ctx, _ in
            guard let p1 = BoardRenderer.squareCenter(String(move.prefix(2)), size: size, flipped: flipped),
                  let p2 = BoardRenderer.squareCenter(String(move.dropFirst(2).prefix(2)), size: size, flipped: flipped) else { return }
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

            var path = Path()
            path.move(to: CGPoint(x: sx + px * shaftHalfW, y: sy + py * shaftHalfW))
            path.addLine(to: CGPoint(x: bx + px * shaftHalfW, y: by + py * shaftHalfW))
            path.addLine(to: CGPoint(x: bx + px * headHalfW, y: by + py * headHalfW))
            path.addLine(to: p2)
            path.addLine(to: CGPoint(x: bx - px * headHalfW, y: by - py * headHalfW))
            path.addLine(to: CGPoint(x: bx - px * shaftHalfW, y: by - py * shaftHalfW))
            path.addLine(to: CGPoint(x: sx - px * shaftHalfW, y: sy - py * shaftHalfW))
            path.closeSubpath()

            ctx.fill(path, with: .color(Color(red: 1, green: 179/255, blue: 67/255).opacity(0.94)))
            ctx.stroke(path, with: .color(Color(red: 16/255, green: 20/255, blue: 22/255).opacity(0.85)), lineWidth: max(2, sq * 0.05))
        }
    }
}
