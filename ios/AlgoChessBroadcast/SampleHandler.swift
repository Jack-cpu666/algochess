import ReplayKit
import CoreImage
import UIKit

/// Native iOS ReplayKit Broadcast Upload Extension.
/// Captures the iPhone screen directly (like Discord), locks onto the 8x8 RoChess board edges,
/// recognizes every piece on all 64 squares using exact 2-stage RoChess template matching,
/// publishes the live detected fake board for debugging, and runs Ember V5 + Round 119 on-device.
class SampleHandler: RPBroadcastSampleHandler {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastProcessTime: CFAbsoluteTime = 0
    private var lastFullFrameTime: CFAbsoluteTime = 0
    private var lastRefineTime: CFAbsoluteTime = 0
    private var lastRefinedSourceCrop: NormalizedCrop?
    private var activeCrop: NormalizedCrop?
    private var pendingPlacement = ""
    private var stableCount = 0
    private var lastAnalyzedPlacement = ""
    private var lastAnalyzedTurn = "w"
    private var hasScannedOnce = false
    private var lockedWhiteOnBottom: Bool?
    private var knownRevision = -1
    private var currentMoves: [String: String] = [:]
    private var analyzing = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        SharedState.broadcastActive = true
        SharedState.statusNote = "Screen broadcast live."
        SharedState.scannedPlacement = ""
        SharedState.scanDebugText = "Waiting for board…"
        SharedState.scanSeq += 1
        pendingPlacement = ""
        stableCount = 0
        lastAnalyzedPlacement = ""
        hasScannedOnce = false
        lockedWhiteOnBottom = nil
        lastRefinedSourceCrop = nil
        activeCrop = nil
        knownRevision = -1
        syncFromSharedStateIfNeeded()
    }

    override func broadcastPaused() {
        SharedState.statusNote = "Screen broadcast paused."
    }

    override func broadcastResumed() {
        SharedState.statusNote = "Screen broadcast resumed."
    }

    override func broadcastFinished() {
        SharedState.broadcastActive = false
        SharedState.statusNote = "Screen broadcast stopped."
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        let now = CFAbsoluteTimeGetCurrent()
        // ~6 FPS stays smooth while keeping memory well below ReplayKit's 50 MB limit.
        guard now - lastProcessTime >= 0.16 else { return }
        lastProcessTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        autoreleasepool {
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let extent = ciImage.extent
            guard extent.width >= 64, extent.height >= 64,
                  let cgImage = ciContext.createCGImage(ciImage, from: extent) else { return }

            if now - lastFullFrameTime >= 0.45 {
                lastFullFrameTime = now
                if let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.65) {
                    SharedState.writeImageAtomically(jpeg, to: SharedState.fullFrameURL)
                }
            }

            // Auto-detect the board once if no crop is saved yet (RoChess exact finder first!).
            if SharedState.crop == nil, let detected = BoardDetector.detect(in: cgImage) {
                SharedState.crop = detected.crop
                SharedState.trackingActive = true
                lastRefinedSourceCrop = detected.crop
                activeCrop = detected.crop
            }

            guard let savedCrop = SharedState.crop else {
                SharedState.frameSeq += 1
                return
            }

            // Snap any new/rough crop tightly to the exact 8x8 RoChess square edges.
            if savedCrop != lastRefinedSourceCrop || activeCrop == nil {
                lastRefinedSourceCrop = savedCrop
                activeCrop = BoardDetector.refineRoChessCrop(savedCrop, in: cgImage)
                lastRefineTime = now
            }

            let crop = activeCrop ?? savedCrop
            let rect = crop.pixelRect(width: cgImage.width, height: cgImage.height)
            guard let cropped = cgImage.cropping(to: rect) else { return }

            if let boardJpeg = UIImage(cgImage: cropped).jpegData(compressionQuality: 0.78) {
                SharedState.writeImageAtomically(boardJpeg, to: SharedState.croppedBoardURL)
            }
            SharedState.frameSeq += 1

            syncFromSharedStateIfNeeded()
            guard SharedState.trackingActive, !analyzing else {
                pendingPlacement = ""
                stableCount = 0
                return
            }

            guard let rgba352 = Self.render352RGBA(cropped) else { return }
            let effectiveOrientation: Int
            if SharedState.orientationOverride != -1 {
                effectiveOrientation = SharedState.orientationOverride
                lockedWhiteOnBottom = (SharedState.orientationOverride == 0)
            } else if let locked = lockedWhiteOnBottom {
                effectiveOrientation = locked ? 0 : 1
            } else {
                effectiveOrientation = -1
            }
            let scan = EmberBridge.shared().scanBoard352RGBA(
                rgba352,
                orientationOverride: effectiveOrientation,
                fallbackTurn: lastAnalyzedTurn
            )
            // Lock orientation once we see a valid board so mid-game attacks never flip the board upside down.
            if SharedState.orientationOverride == -1, lockedWhiteOnBottom == nil, scan.valid {
                lockedWhiteOnBottom = scan.whiteOnBottom
            }

            // If confidence is low or kings are missing, periodically re-snap to RoChess grid edges
            // (handles switching from AlgoChess to RoChess or scrolling the screen).
            if (!scan.valid || scan.meanConfidence < 0.76) && (now - lastRefineTime >= 0.9) {
                lastRefineTime = now
                let reSnapped = BoardDetector.refineRoChessCrop(savedCrop, in: cgImage)
                if reSnapped != crop {
                    activeCrop = reSnapped
                }
            }

            // ALWAYS publish the live detected placement so the fake RoChess pop-up board
            // shows exactly what pieces are currently being detected for easy debugging!
            publishLiveScanDebug(scan)

            guard scan.valid, !scan.placement.isEmpty else {
                pendingPlacement = ""
                stableCount = 0
                return
            }

            if scan.placement == lastAnalyzedPlacement {
                pendingPlacement = ""
                stableCount = 0
                return
            }

            if scan.placement == pendingPlacement {
                stableCount += 1
            } else {
                pendingPlacement = scan.placement
                stableCount = 1
            }

            // Require 2 consecutive matching scans (~0.32s) to ignore piece dragging/animations.
            guard stableCount >= 2 else { return }
            stableCount = 0
            pendingPlacement = ""

            analyzeScannedPosition(scan)
        }
    }

    private func publishLiveScanDebug(_ scan: BoardPieceScan) {
        let totalPcs = scan.whiteCount + scan.blackCount
        let hasWK = scan.placement.contains("K")
        let hasBK = scan.placement.contains("k")
        let debugText: String
        if totalPcs == 0 {
            debugText = "0 pcs"
        } else if !hasWK && !hasBK {
            debugText = "\(totalPcs) pcs · no K/k"
        } else if !hasWK {
            debugText = "\(totalPcs) pcs · no K"
        } else if !hasBK {
            debugText = "\(totalPcs) pcs · no k"
        } else {
            debugText = "\(totalPcs) pcs · \(Int((scan.meanConfidence * 100).rounded()))%"
        }

        let scanFlip: Bool
        if SharedState.orientationOverride == -1 {
            scanFlip = !scan.whiteOnBottom
        } else {
            scanFlip = (SharedState.orientationOverride == 1)
        }

        if SharedState.scannedPlacement != scan.placement
            || SharedState.scanDebugText != debugText
            || SharedState.scanFlipped != scanFlip {
            SharedState.scannedPlacement = scan.placement
            SharedState.scanDebugText = debugText
            SharedState.scanFlipped = scanFlip
            SharedState.scanSeq += 1
        }
    }

    private func syncFromSharedStateIfNeeded() {
        let rev = SharedState.stateRevision
        guard rev != knownRevision else { return }
        knownRevision = rev
        let fen = SharedState.fen
        let parts = fen.split(separator: " ")
        if let p = parts.first {
            lastAnalyzedPlacement = String(p)
        }
        if parts.count > 1 {
            lastAnalyzedTurn = String(parts[1])
        }
        let analysis = EmberBridge.shared().analyzeFEN(fen, movetimeMs: 60, modelFreedom: 100)
        if analysis.error.isEmpty {
            currentMoves = analysis.moves
        }
    }

    private func analyzeScannedPosition(_ scan: BoardPieceScan) {
        analyzing = true
        defer { analyzing = false }

        // 1. If the scanned board matches a legal move from our previous position, use that exact FEN
        //    (preserves castling rights, en passant, move counters, and exact turn!).
        var targetFEN: String?
        var detectedMoveUCI: String?
        for (uci, nextFen) in currentMoves {
            if nextFen.split(separator: " ").first.map(String.init) == scan.placement {
                targetFEN = nextFen
                detectedMoveUCI = uci
                break
            }
        }

        // 2. Otherwise (mid-game join / new game / jumped board), build FEN directly from scanned pieces!
        if targetFEN == nil {
            let turn: String
            if scan.turnCertain {
                turn = scan.inferredTurn
            } else if hasScannedOnce && !lastAnalyzedPlacement.isEmpty {
                turn = (lastAnalyzedTurn == "w") ? "b" : "w"
            } else {
                let filter = SharedState.moveColorFilter
                turn = (filter == "w" || filter == "b") ? filter : SharedState.preferredTurn
            }
            let parts = scan.fen.split(separator: " ").map(String.init)
            if parts.count >= 4 {
                targetFEN = "\(parts[0]) \(turn) \(parts[2]) - 0 1"
            } else {
                targetFEN = scan.fen
            }
        }

        guard let finalFEN = targetFEN else { return }
        if SharedState.orientationOverride == -1 {
            SharedState.flipped = !scan.whiteOnBottom
        }

        let analysis = EmberBridge.shared().analyzeFEN(
            finalFEN,
            movetimeMs: 380,
            modelFreedom: SharedState.modelFreedom
        )
        if !analysis.error.isEmpty {
            SharedState.statusNote = "Scanned board invalid (\(analysis.error))"
            SharedState.stateRevision += 1
            knownRevision = SharedState.stateRevision
            return
        }

        lastAnalyzedPlacement = scan.placement
        hasScannedOnce = true
        let fenParts = analysis.fen.split(separator: " ")
        lastAnalyzedTurn = fenParts.count > 1 ? String(fenParts[1]) : scan.inferredTurn
        currentMoves = analysis.moves

        SharedState.fen = analysis.fen
        SharedState.bestMove = analysis.best
        SharedState.san = analysis.san.isEmpty ? "—" : analysis.san
        SharedState.mode = analysis.mode
        let totalPieces = scan.whiteCount + scan.blackCount
        if !analysis.endReason.isEmpty {
            SharedState.statusNote = analysis.endReason
        } else if let m = detectedMoveUCI {
            SharedState.statusNote = "Live scan · move \(m) → best \(analysis.san)"
        } else {
            SharedState.statusNote = "Scanned \(totalPieces) pcs (\(Int((scan.meanConfidence * 100).rounded()))%) · best \(analysis.san)"
        }
        SharedState.stateRevision += 1
        knownRevision = SharedState.stateRevision
    }

    static func render352RGBA(_ cgImage: CGImage) -> Data? {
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
