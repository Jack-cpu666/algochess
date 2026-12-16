import Foundation
import SwiftUI
import UIKit

final class AppViewModel: ObservableObject {
    @Published var fen: String = SharedState.initialFEN
    @Published var bestMove: String = ""
    @Published var san: String = "…"
    @Published var mode: String = "V5 + Round 119 (On-Device)"
    @Published var statusNote: String = "Checking position…"
    @Published var flipped: Bool = false
    @Published var trackingActive: Bool = false
    @Published var broadcastActive: Bool = false
    @Published var selectedSquare: String = ""
    @Published var pendingPromotions: [LegalMoveOption] = []
    @Published var liveBoardImage: UIImage?
    @Published var liveScreenImage: UIImage?
    @Published var crop: NormalizedCrop? = SharedState.crop
    @Published var showCropSheet: Bool = false
    @Published var compactPiP: Bool = true

    let pip = BoardPiPController()

    private var options: [LegalMoveOption] = []
    private var undoStack: [String] = []
    private var lastFrameSeq = -1
    private var lastStateRev = -1
    private var syncTimer: Timer?
    private let engineQueue = DispatchQueue(label: "com.algochess.engine", qos: .userInitiated)

    init() {
        SharedState.fen = fen
        SharedState.flipped = flipped
        SharedState.orientationOverride = -1
        SharedState.trackingActive = false
        analyze(fen)

        pip.startFeeding { [weak self] in
            guard let self = self else {
                return BoardRenderer.renderCompactPiPImage(liveBoard: nil, fen: SharedState.initialFEN, flipped: false, move: "", san: "—")
            }
            if self.compactPiP {
                return BoardRenderer.renderCompactPiPImage(
                    liveBoard: self.liveBoardImage?.cgImage,
                    fen: self.fen,
                    flipped: self.flipped,
                    move: self.bestMove,
                    san: self.san
                )
            }
            return BoardRenderer.renderBoardOnlyImage(
                liveBoard: self.liveBoardImage?.cgImage,
                fen: self.fen,
                flipped: self.flipped,
                move: self.bestMove,
                size: 512
            )
        }

        syncTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            self?.pollSharedState()
        }
    }

    deinit {
        syncTimer?.invalidate()
        pip.stopFeeding()
    }

    var legalTargetsForSelected: Set<String> {
        guard !selectedSquare.isEmpty else { return [] }
        return Set(options.filter { $0.uci.hasPrefix(selectedSquare) }.map { String($0.uci.dropFirst(2).prefix(2)) })
    }

    var movePathText: String {
        guard bestMove.count >= 4 else { return "" }
        return "\(bestMove.prefix(2)) → \(bestMove.dropFirst(2))"
    }

    var currentTurn: String {
        let parts = fen.split(separator: " ")
        return (parts.count > 1 && parts[1] == "b") ? "b" : "w"
    }

    var turnText: String {
        currentTurn == "b" ? "Black to move" : "White to move"
    }

    func analyze(_ targetFEN: String) {
        selectedSquare = ""
        pendingPromotions = []
        san = "…"
        bestMove = ""
        statusNote = "Ember V5 + Round 119 thinking…"
        engineQueue.async { [weak self] in
            let res = EmberBridge.shared().analyzeFEN(targetFEN, movetimeMs: 420)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !res.error.isEmpty {
                    self.statusNote = res.error
                    self.san = "—"
                    return
                }
                self.fen = res.fen
                self.mode = res.mode
                self.bestMove = res.best
                self.san = res.san.isEmpty ? "—" : res.san
                self.options = res.endReason.isEmpty
                    ? MoveTracker.buildOptions(fen: res.fen, moves: res.moves, flipped: self.flipped)
                    : []
                self.statusNote = res.endReason.isEmpty
                    ? (EmberBridge.shared().hasRound119() ? "Round 119 style enabled (100% on-device)." : "Plain Ember V5.")
                    : res.endReason
                self.pushSharedState()
            }
        }
    }

    /// Scans the current live cropped screenshared board directly into a FEN using the native C++ piece recognizer.
    func scanLiveBoardNow() {
        guard let cg = liveBoardImage?.cgImage else {
            statusNote = "No live cropped board yet. Start Share and Select Board first."
            return
        }
        statusNote = "Scanning pieces on board…"
        let fallback = currentTurn
        let overrideOrient = SharedState.orientationOverride
        engineQueue.async { [weak self] in
            guard let rgba = Self.render256RGBA(cg) else { return }
            let scan = EmberBridge.shared().scanBoard256RGBA(
                rgba,
                orientationOverride: overrideOrient,
                fallbackTurn: fallback
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard scan.valid else {
                    self.statusNote = "Could not detect both kings — check board crop alignment."
                    return
                }
                if overrideOrient == -1 {
                    self.flipped = !scan.whiteOnBottom
                }
                self.undoStack.append(self.fen)
                self.statusNote = "Detected \(scan.whiteCount + scan.blackCount) pieces (\(Int(scan.meanConfidence * 100))%). Analyzing…"
                self.analyze(scan.fen)
            }
        }
    }

    func toggleSideToMove() {
        var parts = fen.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return }
        let nextTurn = (parts[1] == "w") ? "b" : "w"
        parts[1] = nextTurn
        if parts.count >= 4 { parts[3] = "-" }
        SharedState.preferredTurn = nextTurn
        analyze(parts.joined(separator: " "))
    }

    func tapSquare(_ sq: String) {
        guard !options.isEmpty else { return }
        pendingPromotions = []
        if !selectedSquare.isEmpty {
            if selectedSquare == sq {
                selectedSquare = ""
                return
            }
            let matches = options.filter { $0.uci.hasPrefix(selectedSquare) && String($0.uci.dropFirst(2).prefix(2)) == sq }
            if matches.count == 1 {
                commitMove(matches[0])
                return
            } else if matches.count > 1 {
                pendingPromotions = matches
                return
            }
        }
        selectedSquare = options.contains(where: { $0.uci.hasPrefix(sq) }) ? sq : ""
    }

    func commitMove(_ opt: LegalMoveOption) {
        undoStack.append(fen)
        selectedSquare = ""
        pendingPromotions = []
        fen = opt.nextFEN
        analyze(fen)
    }

    func flipBoard() {
        flipped.toggle()
        SharedState.orientationOverride = flipped ? 1 : 0
        selectedSquare = ""
        options = options.map { LegalMoveOption(uci: $0.uci, nextFEN: $0.nextFEN, changes: $0.changes.map { 63 - $0 }) }
        pushSharedState()
    }

    func resetGame() {
        trackingActive = false
        SharedState.orientationOverride = -1
        undoStack.removeAll()
        fen = SharedState.initialFEN
        analyze(fen)
    }

    func undoMove() {
        guard let prev = undoStack.popLast() else {
            statusNote = "No previous move to undo."
            return
        }
        trackingActive = false
        fen = prev
        analyze(fen)
    }

    func loadFEN(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        trackingActive = false
        undoStack.removeAll()
        analyze(trimmed)
    }

    func toggleTracking() {
        guard crop != nil else {
            statusNote = "Select the board crop first."
            return
        }
        trackingActive.toggle()
        pushSharedState()
        statusNote = trackingActive ? "Live piece scanning active — switch to your chess app!" : "Live scan paused."
    }

    func applyCrop(_ newCrop: NormalizedCrop) {
        crop = newCrop
        SharedState.crop = newCrop
        SharedState.orientationOverride = -1
        trackingActive = true
        pushSharedState()
        statusNote = "Board selected & Live Scan active! Open Pop-up Board and switch to your game."
    }

    private func pushSharedState() {
        SharedState.fen = fen
        SharedState.bestMove = bestMove
        SharedState.san = san
        SharedState.mode = mode
        SharedState.flipped = flipped
        SharedState.trackingActive = trackingActive
        SharedState.stateRevision += 1
        lastStateRev = SharedState.stateRevision
    }

    private func pollSharedState() {
        broadcastActive = SharedState.broadcastActive
        if SharedState.crop != crop {
            crop = SharedState.crop
        }
        let seq = SharedState.frameSeq
        if seq != lastFrameSeq || (showCropSheet && liveScreenImage == nil) {
            lastFrameSeq = seq
            if let data = try? Data(contentsOf: SharedState.croppedBoardURL), let img = UIImage(data: data) {
                liveBoardImage = img
            }
            if showCropSheet, let data = try? Data(contentsOf: SharedState.fullFrameURL), let img = UIImage(data: data) {
                liveScreenImage = img
            }
        }
        let rev = SharedState.stateRevision
        if rev != lastStateRev {
            lastStateRev = rev
            fen = SharedState.fen
            bestMove = SharedState.bestMove
            san = SharedState.san
            flipped = SharedState.flipped
            statusNote = SharedState.statusNote
            trackingActive = SharedState.trackingActive
            let curFen = fen
            let curFlipped = flipped
            engineQueue.async { [weak self] in
                let analysis = EmberBridge.shared().analyzeFEN(curFen, movetimeMs: 60)
                if analysis.error.isEmpty {
                    let opts = MoveTracker.buildOptions(fen: analysis.fen, moves: analysis.moves, flipped: curFlipped)
                    DispatchQueue.main.async { self?.options = opts }
                }
            }
        }
    }

    private static func render256RGBA(_ cgImage: CGImage) -> Data? {
        let size = 256
        var data = Data(count: size * size * 4)
        let ok = data.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: size * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return ok ? data : nil
    }
}
