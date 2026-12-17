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
    @Published var scannedPlacement: String = ""
    @Published var scanDebugText: String = ""
    @Published var scanFlipped: Bool = false
    @Published var crop: NormalizedCrop? = SharedState.crop
    @Published var showCropSheet: Bool = false
    @Published var compactPiP: Bool = true
    @Published var moveColorFilter: String = SharedState.moveColorFilter {
        didSet { SharedState.moveColorFilter = moveColorFilter }
    }
    /// 0 = Smartest (Pure Ember V5) .. 100 = Pure Round 119 (raw model style & mistakes)
    @Published var modelFreedom: Double = Double(SharedState.modelFreedom)

    let pip = BoardPiPController()

    private var options: [LegalMoveOption] = []
    private var undoStack: [String] = []
    private var lastFrameSeq = -1
    private var lastScanSeq = -1
    private var lastStateRev = -1
    private var syncTimer: Timer?
    private var freedomDebounceItem: DispatchWorkItem?
    private var suppressSliderOnChange = false
    private var analysisGen = 0
    private let engineQueue = DispatchQueue(label: "com.algochess.engine", qos: .userInitiated)

    init() {
        SharedState.fen = fen
        SharedState.flipped = flipped
        SharedState.orientationOverride = -1
        // Restore saved board area and auto-enable live tracking if a crop is already saved!
        let hasSavedCrop = (crop != nil)
        trackingActive = hasSavedCrop
        SharedState.trackingActive = hasSavedCrop
        SharedState.scannedPlacement = ""
        SharedState.scanDebugText = ""
        analyze(fen)

        // Pop-up window ALWAYS renders the fake detected RoChess board (NEVER raw screen video)
        // so you can see exactly which pieces are being detected + the live move arrow.
        pip.startFeeding { [weak self] in
            guard let self = self else {
                return BoardRenderer.renderCompactPiPImage(
                    fen: SharedState.initialFEN,
                    flipped: false,
                    move: "",
                    san: "—"
                )
            }
            let useLiveScan = !self.scannedPlacement.isEmpty
            let analyzedPlacement = self.fen.split(separator: " ").first.map(String.init) ?? ""
            let scanMatchesAnalyzed = !useLiveScan || (self.scannedPlacement == analyzedPlacement)
            let allowedColor = self.shouldShowMoveForCurrentTurn

            let displayFen = useLiveScan ? self.scannedPlacement : self.fen
            let displayFlipped = useLiveScan ? self.scanFlipped : self.flipped
            let displayMove = (scanMatchesAnalyzed && allowedColor) ? self.bestMove : ""
            let displaySan: String
            if !scanMatchesAnalyzed {
                displaySan = "…"
            } else if !allowedColor {
                displaySan = "Wait"
            } else {
                displaySan = self.san
            }
            let debugLabel = useLiveScan ? self.scanDebugText : (self.scanDebugText.isEmpty ? "Manual" : self.scanDebugText)

            if self.compactPiP {
                return BoardRenderer.renderCompactPiPImage(
                    fen: displayFen,
                    flipped: displayFlipped,
                    move: displayMove,
                    san: displaySan,
                    debugLabel: debugLabel,
                    turnLabel: self.turnText
                )
            }
            return BoardRenderer.renderBoardOnlyImage(
                fen: displayFen,
                flipped: displayFlipped,
                move: displayMove,
                size: 512
            )
        }

        syncTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in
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

    var shouldShowMoveForCurrentTurn: Bool {
        moveColorFilter == "both" || moveColorFilter == currentTurn
    }

    var visibleBestMove: String {
        shouldShowMoveForCurrentTurn ? bestMove : ""
    }

    var visibleSan: String {
        shouldShowMoveForCurrentTurn ? san : "Wait"
    }

    var movePathText: String {
        if !shouldShowMoveForCurrentTurn {
            return currentTurn == "w" ? "Waiting for White…" : "Waiting for Black…"
        }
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

    var modelFreedomInt: Int {
        max(0, min(100, Int(modelFreedom.rounded())))
    }

    var modelMarginCp: Int {
        let f = modelFreedomInt
        if f == 0 { return 0 }
        if f >= 100 { return 100000 }
        return Int((0.115 * Double(f * f) + 0.5 * Double(f)).rounded())
    }

    var modelFreedomBadge: String {
        let f = modelFreedomInt
        if f == 0 { return "0 · Smart (Ember V5)" }
        if f >= 100 { return "100 · Pure Round 119" }
        return "\(f) · ±\(modelMarginCp) cp"
    }

    func setModelFreedom(_ value: Int, immediate: Bool = true) {
        let clamped = max(0, min(100, value))
        if modelFreedomInt != clamped {
            suppressSliderOnChange = true
            modelFreedom = Double(clamped)
        }
        SharedState.modelFreedom = clamped
        scheduleFreedomReanalyze(immediate: immediate)
    }

    func onModelFreedomSliderChanged() {
        if suppressSliderOnChange {
            suppressSliderOnChange = false
            return
        }
        let clamped = modelFreedomInt
        SharedState.modelFreedom = clamped
        scheduleFreedomReanalyze(immediate: false)
    }

    private func scheduleFreedomReanalyze(immediate: Bool) {
        freedomDebounceItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.analyze(self.fen)
        }
        freedomDebounceItem = item
        if immediate {
            DispatchQueue.main.async(execute: item)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: item)
        }
    }

    func analyze(_ targetFEN: String) {
        selectedSquare = ""
        pendingPromotions = []
        san = "…"
        bestMove = ""
        analysisGen += 1
        let gen = analysisGen
        let freedom = modelFreedomInt
        let cp = modelMarginCp
        statusNote = freedom == 0
            ? "Ember V5 thinking…"
            : (freedom >= 100 ? "Round 119 thinking…" : "Round 119 (±\(cp) cp) thinking…")
        engineQueue.async { [weak self] in
            let res = EmberBridge.shared().analyzeFEN(targetFEN, movetimeMs: 420, modelFreedom: freedom)
            DispatchQueue.main.async {
                guard let self = self, self.analysisGen == gen else { return }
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
                if !res.endReason.isEmpty {
                    self.statusNote = res.endReason
                } else if !EmberBridge.shared().hasRound119() || freedom == 0 {
                    self.statusNote = "Pure Ember V5 search (0 = smartest)."
                } else if freedom >= 100 {
                    self.statusNote = "Pure Round 119 neural model (100 = full style & mistakes)."
                } else {
                    self.statusNote = "Round 119 picks moves within ±\(cp) cp of Ember V5."
                }
                self.pushSharedState()
            }
        }
    }

    /// Scans the current live cropped screenshared board directly into a FEN using the exact RoChess C++ detector.
    func scanLiveBoardNow() {
        guard let cg = liveBoardImage?.cgImage else {
            statusNote = "No live cropped board yet. Start Share and Select Board first."
            return
        }
        statusNote = "Scanning pieces on board…"
        let fallback = currentTurn
        let overrideOrient = SharedState.orientationOverride
        engineQueue.async { [weak self] in
            guard let rgba = Self.render352RGBA(cg) else { return }
            let scan = EmberBridge.shared().scanBoard352RGBA(
                rgba,
                orientationOverride: overrideOrient,
                fallbackTurn: fallback
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                let totalPcs = scan.whiteCount + scan.blackCount
                let hasWK = scan.placement.contains("K")
                let hasBK = scan.placement.contains("k")
                self.scannedPlacement = scan.placement
                self.scanFlipped = (overrideOrient == -1) ? !scan.whiteOnBottom : (overrideOrient == 1)
                if totalPcs == 0 {
                    self.scanDebugText = "0 pcs"
                } else if !hasWK && !hasBK {
                    self.scanDebugText = "\(totalPcs) pcs · no K/k"
                } else if !hasWK {
                    self.scanDebugText = "\(totalPcs) pcs · no K"
                } else if !hasBK {
                    self.scanDebugText = "\(totalPcs) pcs · no k"
                } else {
                    self.scanDebugText = "\(totalPcs) pcs · \(Int((scan.meanConfidence * 100).rounded()))%"
                }

                guard scan.valid else {
                    self.statusNote = "Detected \(self.scanDebugText) — check fake board & crop alignment."
                    return
                }
                if overrideOrient == -1 {
                    self.flipped = !scan.whiteOnBottom
                }
                self.undoStack.append(self.fen)
                self.statusNote = "Detected \(totalPcs) pieces (\(Int((scan.meanConfidence * 100).rounded()))%). Analyzing…"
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
        scannedPlacement = ""
        scanDebugText = ""
        fen = opt.nextFEN
        analyze(fen)
    }

    func flipBoard() {
        flipped.toggle()
        scanFlipped = flipped
        SharedState.orientationOverride = flipped ? 1 : 0
        SharedState.scanFlipped = flipped
        selectedSquare = ""
        options = options.map { LegalMoveOption(uci: $0.uci, nextFEN: $0.nextFEN, changes: $0.changes.map { 63 - $0 }) }
        pushSharedState()
    }

    func resetGame() {
        trackingActive = false
        scannedPlacement = ""
        scanDebugText = ""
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
        scannedPlacement = ""
        scanDebugText = ""
        fen = prev
        analyze(fen)
    }

    func loadFEN(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        trackingActive = false
        scannedPlacement = ""
        scanDebugText = ""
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
        let refined: NormalizedCrop
        if let cg = liveScreenImage?.cgImage {
            refined = BoardDetector.refineRoChessCrop(newCrop, in: cg)
        } else {
            refined = newCrop
        }
        crop = refined
        SharedState.crop = refined
        SharedState.orientationOverride = -1
        trackingActive = true
        pushSharedState()
        statusNote = "Board locked & Live Scan active! Open Pop-up Board and switch to your game."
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
        let sSeq = SharedState.scanSeq
        if sSeq != lastScanSeq {
            lastScanSeq = sSeq
            scannedPlacement = SharedState.scannedPlacement
            scanDebugText = SharedState.scanDebugText
            scanFlipped = SharedState.scanFlipped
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
            mode = SharedState.mode
            flipped = SharedState.flipped
            statusNote = SharedState.statusNote
            trackingActive = SharedState.trackingActive
            let curFen = fen
            let curFlipped = flipped
            engineQueue.async { [weak self] in
                let analysis = EmberBridge.shared().analyzeFEN(curFen, movetimeMs: 60, modelFreedom: 100)
                if analysis.error.isEmpty {
                    let opts = MoveTracker.buildOptions(fen: analysis.fen, moves: analysis.moves, flipped: curFlipped)
                    DispatchQueue.main.async { self?.options = opts }
                }
            }
        }
    }

    private static func render352RGBA(_ cgImage: CGImage) -> Data? {
        let size = 352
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
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return ok ? data : nil
    }
}
