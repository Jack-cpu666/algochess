import ReplayKit
import CoreImage
import UIKit

/// Native iOS ReplayKit Broadcast Upload Extension.
/// Captures the iPhone screen directly (like Discord), crops the chess board,
/// recognizes every piece on all 64 squares (works mid-game or from move 1!),
/// and runs Ember V5 + Round 119 on-device in the background.
class SampleHandler: RPBroadcastSampleHandler {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastProcessTime: CFAbsoluteTime = 0
    private var lastFullFrameTime: CFAbsoluteTime = 0
    private var pendingPlacement = ""
    private var stableCount = 0
    private var lastAnalyzedPlacement = ""
    private var lastAnalyzedTurn = "w"
    private var knownRevision = -1
    private var currentMoves: [String: String] = [:]
    private var analyzing = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        SharedState.broadcastActive = true
        SharedState.statusNote = "Screen broadcast live."
        pendingPlacement = ""
        stableCount = 0
        lastAnalyzedPlacement = ""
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

            // Auto-detect the board once if no crop is saved yet.
            if SharedState.crop == nil, let detected = BoardDetector.detect(in: cgImage) {
                SharedState.crop = detected.crop
            }

            guard let crop = SharedState.crop else {
                SharedState.frameSeq += 1
                return
            }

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

            guard let rgba256 = Self.render256RGBA(cropped) else { return }
            let scan = EmberBridge.shared().scanBoard256RGBA(
                rgba256,
                orientationOverride: SharedState.orientationOverride,
                fallbackTurn: lastAnalyzedTurn
            )
            guard scan.valid, !scan.placement.isEmpty else { return }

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

            // Require 2 consecutive matching scans (~0.32s) to ignore animations/dragging.
            guard stableCount >= 2 else { return }
            stableCount = 0
            pendingPlacement = ""

            analyzeScannedPosition(scan)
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
        let analysis = EmberBridge.shared().analyzeFEN(fen, movetimeMs: 80)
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
            } else if !lastAnalyzedPlacement.isEmpty {
                turn = (lastAnalyzedTurn == "w") ? "b" : "w"
            } else {
                turn = SharedState.preferredTurn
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

        let analysis = EmberBridge.shared().analyzeFEN(finalFEN, movetimeMs: 380)
        if !analysis.error.isEmpty {
            SharedState.statusNote = "Scanned board invalid (\(analysis.error))"
            return
        }

        lastAnalyzedPlacement = scan.placement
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
            SharedState.statusNote = "Scanned \(totalPieces) pcs (\(Int(scan.meanConfidence * 100))%) · best \(analysis.san)"
        }
        SharedState.stateRevision += 1
        knownRevision = SharedState.stateRevision
    }

    static func render256RGBA(_ cgImage: CGImage) -> Data? {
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
