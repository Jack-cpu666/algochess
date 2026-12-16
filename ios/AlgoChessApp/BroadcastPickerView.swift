import SwiftUI
import ReplayKit

/// Wraps Apple's native RPSystemBroadcastPickerView (the same full-screen broadcast picker Discord uses).
struct BroadcastPickerView: UIViewRepresentable {
    let preferredExtensionBundleID: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 52, height: 52))
        picker.preferredExtension = preferredExtensionBundleID
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.imageView?.tintColor = UIColor(red: 16/255, green: 39/255, blue: 25/255, alpha: 1)
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtensionBundleID
    }
}
