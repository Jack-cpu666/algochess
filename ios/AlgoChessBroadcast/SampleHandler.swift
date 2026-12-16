import ReplayKit
import CoreImage
import UIKit

/// Native iOS ReplayKit Broadcast Upload Extension.
/// Captures the iPhone screen directly (like Discord), crops the chess board,
/// tracks legal moves, and runs Ember V5 + Round 119 on-device in the background.
class SampleHandler: RPBroadcastSampleHandler {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastProcessTime: CFAbsoluteTime = 0
    private var lastFullFrameTime: CFAbsoluteTime = 0
    private var baseline: [[Float]]?
    private var lastCandidateMove = ""
    private var stableCount = 0
    private var knownRevision = -1
    private var currentOptions: [LegalMoveOption] = []
    private var analyzing = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        SharedState.broadcastActive = true
        SharedState.statusNote = "Screen broadcast live."
        baseline = nil
        stableCount = 0
        lastCandidateMove = ""
        knownRevision = -1
        refreshEngineOptionsIfNeeded()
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
        // Process at ~7 FPS to stay well within ReplayKit's 50 MB extension memory limit.
        guard now - lastProcessTime >= 0.14 else { return }
        lastProcessTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        autoreleasepool {
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let extent = ciImage.extent
            guard extent.width >= 64, extent.height >= 64,
                  let cgImage = ciContext.createCGImage(ciImage, from: extent) else { return }

            // Save downscaled full-screen frame every ~0.5s for the live crop picker.
            if now - lastFullFrameTime >= 0.45 {
                lastFullFrameTime = now
                if let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.65) {
                    SharedState.writeImageAtomically(jpeg, to: SharedState.fullFrameURL)
                }
            }

            // Auto-detect once if no crop is saved yet.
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

            refreshEngineOptionsIfNeeded()
            guard SharedState.trackingActive, !analyzing, !currentOptions.isEmpty else {
                baseline = nil
                stableCount = 0
                return
            }

            guard let features = MoveTracker.sampleFeatures(from: cropped) else { return }
            guard let base = baseline else {
                baseline = features
                return
            }

            switch MoveTracker.match(baseline: base, now: features, options: currentOptions) {
            case .match(let opt):
                if lastCandidateMove == opt.uci {
                    stableCount += 1
                } else {
                    lastCandidateMove = opt.uci
                    stableCount = 1
                }
                if stableCount >= 3 {
                    baseline = features
                    stableCount = 0
                    lastCandidateMove = ""
                    runOnDeviceAnalysis(for: opt)
                }
            case .promotion(let moves):
                if let first = moves.first {
                    SharedState.statusNote = "Promotion on \(first.uci.dropFirst(2).prefix(2)) — open AlgoChess to pick piece."
                }
                stableCount = 0
            case .ambiguous, .idle:
                stableCount = 0
                lastCandidateMove = ""
            }
        }
    }

    private func refreshEngineOptionsIfNeeded() {
        let rev = SharedState.stateRevision
        guard rev != knownRevision else { return }
        knownRevision = rev
        baseline = nil
        stableCount = 0
        lastCandidateMove = ""
        let analysis = EmberBridge.shared().analyzeFEN(SharedState.fen, movetimeMs: 120)
        if analysis.error.isEmpty {
            currentOptions = MoveTracker.buildOptions(
                fen: analysis.fen,
                moves: analysis.moves,
                flipped: SharedState.flipped
            )
        }
    }

    private func runOnDeviceAnalysis(for move: LegalMoveOption) {
        analyzing = true
        defer { analyzing = false }
        SharedState.fen = move.nextFEN
        SharedState.statusNote = "Tracking · last move \(move.uci)"
        let analysis = EmberBridge.shared().analyzeFEN(move.nextFEN, movetimeMs: 420)
        if analysis.error.isEmpty {
            SharedState.fen = analysis.fen
            SharedState.bestMove = analysis.best
            SharedState.san = analysis.san.isEmpty ? "—" : analysis.san
            SharedState.mode = analysis.mode
            if !analysis.endReason.isEmpty {
                SharedState.trackingActive = false
                SharedState.statusNote = analysis.endReason
                currentOptions = []
            } else {
                currentOptions = MoveTracker.buildOptions(
                    fen: analysis.fen,
                    moves: analysis.moves,
                    flipped: SharedState.flipped
                )
            }
            SharedState.stateRevision += 1
            knownRevision = SharedState.stateRevision
        }
    }
}
