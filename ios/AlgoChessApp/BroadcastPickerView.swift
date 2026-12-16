import SwiftUI
import ReplayKit

/// Finds the actual embedded ReplayKit broadcast extension bundle ID at runtime
/// (handles re-signed bundle IDs from iloader / AltStore / SideStore / Sideloadly / Xcode).
func resolvedBroadcastExtensionBundleID() -> String? {
    guard let pluginsURL = Bundle.main.builtInPlugInsURL,
          let items = try? FileManager.default.contentsOfDirectory(at: pluginsURL, includingPropertiesForKeys: nil) else {
        return nil
    }
    for url in items where url.pathExtension == "appex" {
        if let bundle = Bundle(url: url),
           let ext = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
           let point = ext["NSExtensionPointIdentifier"] as? String,
           point == "com.apple.broadcast-services-upload",
           let bid = bundle.bundleIdentifier {
            return bid
        }
    }
    return nil
}

/// Full-size Share Screen button where the real RPSystemBroadcastPickerView receives direct native touches
/// across the entire button area (100% reliable on iOS 16–26+).
struct BroadcastShareButton: View {
    let isLive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isLive ? "record.circle.fill" : "rectangle.inset.filled.and.person.filled")
                .foregroundColor(isLive ? .red : Color(red: 16/255, green: 39/255, blue: 25/255))
            Text(isLive ? "Broadcast Live" : "Share Screen")
                .font(.subheadline.bold())
                .foregroundColor(Color(red: 16/255, green: 39/255, blue: 25/255))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(red: 169/255, green: 236/255, blue: 200/255))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            FullAreaBroadcastPicker()
                .clipShape(RoundedRectangle(cornerRadius: 10))
        )
    }
}

private struct FullAreaBroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> FullTapBroadcastContainer {
        FullTapBroadcastContainer()
    }

    func updateUIView(_ uiView: FullTapBroadcastContainer, context: Context) {
        uiView.refreshExtension()
    }
}

private final class FullTapBroadcastContainer: UIView {
    private let picker = RPSystemBroadcastPickerView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        picker.showsMicrophoneButton = false
        picker.backgroundColor = .clear
        addSubview(picker)
        refreshExtension()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshExtension() {
        picker.preferredExtension = resolvedBroadcastExtensionBundleID()
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.setImage(nil, for: .normal)
                button.setTitle(nil, for: .normal)
                button.backgroundColor = .clear
                button.frame = bounds
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picker.frame = bounds
        for subview in picker.subviews {
            subview.frame = bounds
            if let button = subview as? UIButton {
                button.setImage(nil, for: .normal)
                button.setTitle(nil, for: .normal)
                button.backgroundColor = .clear
            }
        }
    }
}
