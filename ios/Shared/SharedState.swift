import Foundation
import CoreGraphics

public struct NormalizedCrop: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = max(0, min(0.99, x))
        self.y = max(0, min(0.99, y))
        self.w = max(0.01, min(1.0 - self.x, w))
        self.h = max(0.01, min(1.0 - self.y, h))
    }

    public func pixelRect(width: Int, height: Int) -> CGRect {
        let fw = Double(width), fh = Double(height)
        let sx = max(0, min(fw - 1, x * fw))
        let sy = max(0, min(fh - 1, y * fh))
        let sw = max(1, min(fw - sx, w * fw))
        let sh = max(1, min(fh - sy, h * fh))
        return CGRect(x: sx, y: sy, width: sw, height: sh)
    }
}

public enum SharedState {
    /// Resolves the active App Group dynamically so both Xcode and re-signed sideloads (iloader/AltStore/SideStore)
    /// share the exact same container between AlgoChess and AlgoChessBroadcast.
    public static let appGroupID: String = {
        var candidates: [String] = []
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates.append(contentsOf: altGroups)
        }
        candidates.append("group.com.algochess.shared")
        if let bid = Bundle.main.bundleIdentifier {
            let base = bid.hasSuffix(".broadcast") ? String(bid.dropLast(".broadcast".count)) : bid
            candidates.append("group.\(base)")
        }
        for id in candidates {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
                return id
            }
        }
        return candidates.first ?? "group.com.algochess.shared"
    }()
    public static let initialFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? FileManager.default.temporaryDirectory
    }

    public static var fullFrameURL: URL { containerURL.appendingPathComponent("live_screen.jpg") }
    public static var croppedBoardURL: URL { containerURL.appendingPathComponent("live_board.jpg") }
    public static var savedCropURL: URL { containerURL.appendingPathComponent("saved_crop.json") }

    public static var fen: String {
        get { defaults.string(forKey: "fen") ?? initialFEN }
        set { defaults.set(newValue, forKey: "fen") }
    }

    public static var bestMove: String {
        get { defaults.string(forKey: "bestMove") ?? "" }
        set { defaults.set(newValue, forKey: "bestMove") }
    }

    public static var san: String {
        get { defaults.string(forKey: "san") ?? "—" }
        set { defaults.set(newValue, forKey: "san") }
    }

    public static var mode: String {
        get { defaults.string(forKey: "mode") ?? "V5 + Round 119 (On-Device)" }
        set { defaults.set(newValue, forKey: "mode") }
    }

    public static var statusNote: String {
        get { defaults.string(forKey: "statusNote") ?? "Ready" }
        set { defaults.set(newValue, forKey: "statusNote") }
    }

    public static var flipped: Bool {
        get { defaults.bool(forKey: "flipped") }
        set { defaults.set(newValue, forKey: "flipped") }
    }

    /// -1 = auto-detect from piece positions, 0 = white on bottom, 1 = black on bottom
    public static var orientationOverride: Int {
        get {
            if defaults.object(forKey: "orientationOverride") == nil { return -1 }
            return defaults.integer(forKey: "orientationOverride")
        }
        set { defaults.set(newValue, forKey: "orientationOverride") }
    }

    public static var preferredTurn: String {
        get { defaults.string(forKey: "preferredTurn") ?? "w" }
        set { defaults.set(newValue, forKey: "preferredTurn") }
    }

    /// Which side's suggested moves to display: "both", "w" (White only), or "b" (Black only).
    public static var moveColorFilter: String {
        get { defaults.string(forKey: "moveColorFilter") ?? "both" }
        set { defaults.set(newValue, forKey: "moveColorFilter") }
    }

    /// 0 = Smartest (Pure Ember V5, 0 cp margin) .. 100 = Pure Round 119 model (full style & mistakes).
    public static var modelFreedom: Int {
        get {
            if defaults.object(forKey: "modelFreedom") == nil { return 50 }
            return max(0, min(100, defaults.integer(forKey: "modelFreedom")))
        }
        set { defaults.set(max(0, min(100, newValue)), forKey: "modelFreedom") }
    }

    public static var trackingActive: Bool {
        get { defaults.bool(forKey: "trackingActive") }
        set { defaults.set(newValue, forKey: "trackingActive") }
    }

    public static var broadcastActive: Bool {
        get { defaults.bool(forKey: "broadcastActive") }
        set { defaults.set(newValue, forKey: "broadcastActive") }
    }

    public static var frameSeq: Int {
        get { defaults.integer(forKey: "frameSeq") }
        set { defaults.set(newValue, forKey: "frameSeq") }
    }

    public static var scanSeq: Int {
        get { defaults.integer(forKey: "scanSeq") }
        set { defaults.set(newValue, forKey: "scanSeq") }
    }

    /// Raw detected piece placement from the latest live frame (always updated, even if <2 kings,
    /// so the fake RoChess pop-up board shows real-time debug detection).
    public static var scannedPlacement: String {
        get { defaults.string(forKey: "scannedPlacement") ?? "" }
        set { defaults.set(newValue, forKey: "scannedPlacement") }
    }

    public static var scanDebugText: String {
        get { defaults.string(forKey: "scanDebugText") ?? "" }
        set { defaults.set(newValue, forKey: "scanDebugText") }
    }

    public static var scanFlipped: Bool {
        get { defaults.bool(forKey: "scanFlipped") }
        set { defaults.set(newValue, forKey: "scanFlipped") }
    }

    public static var stateRevision: Int {
        get { defaults.integer(forKey: "stateRevision") }
        set { defaults.set(newValue, forKey: "stateRevision") }
    }

    public static var crop: NormalizedCrop? {
        get {
            if let fileData = try? Data(contentsOf: savedCropURL),
               let decoded = try? JSONDecoder().decode(NormalizedCrop.self, from: fileData) {
                return decoded
            }
            guard let data = defaults.data(forKey: "crop") else { return nil }
            return try? JSONDecoder().decode(NormalizedCrop.self, from: data)
        }
        set {
            if let v = newValue, let data = try? JSONEncoder().encode(v) {
                defaults.set(data, forKey: "crop")
                defaults.synchronize()
                writeImageAtomically(data, to: savedCropURL)
            } else {
                defaults.removeObject(forKey: "crop")
                defaults.synchronize()
                try? FileManager.default.removeItem(at: savedCropURL)
            }
        }
    }

    public static func writeImageAtomically(_ data: Data, to url: URL) {
        let tmp = url.appendingPathExtension("tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try? FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } catch {
            try? data.write(to: url, options: .atomic)
        }
    }
}
