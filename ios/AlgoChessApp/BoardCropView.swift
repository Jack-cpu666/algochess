import SwiftUI

struct BoardCropView: View {
    @ObservedObject var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NormalizedCrop
    @State private var note: String = "Drag or tap Auto-detect to align the 8×8 grid with your chess board."

    init(vm: AppViewModel) {
        self.vm = vm
        _draft = State(initialValue: vm.crop ?? NormalizedCrop(x: 0, y: 0.32, w: 1.0, h: 0.46))
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                if let img = vm.liveScreenImage {
                    GeometryReader { geo in
                        let aspect = img.size.width / max(1, img.size.height)
                        let fitW = min(geo.size.width, geo.size.height * aspect)
                        let fitH = fitW / aspect
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: img)
                                .resizable()
                                .frame(width: fitW, height: fitH)

                            let rx = draft.x * fitW
                            let ry = draft.y * fitH
                            let rw = draft.w * fitW
                            let rh = draft.h * fitH

                            // 8x8 alignment grid overlay
                            Path { p in
                                p.addRect(CGRect(x: rx, y: ry, width: rw, height: rh))
                                for k in 1..<8 {
                                    let gx = rx + rw * CGFloat(k) / 8
                                    let gy = ry + rh * CGFloat(k) / 8
                                    p.move(to: CGPoint(x: gx, y: ry))
                                    p.addLine(to: CGPoint(x: gx, y: ry + rh))
                                    p.move(to: CGPoint(x: rx, y: gy))
                                    p.addLine(to: CGPoint(x: rx + rw, y: gy))
                                }
                            }
                            .stroke(Color(red: 169/255, green: 236/255, blue: 200/255), lineWidth: 2)
                        }
                        .frame(width: fitW, height: fitH)
                        .gesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { val in
                                    let startX = max(0, min(fitW, val.startLocation.x))
                                    let startY = max(0, min(fitH, val.startLocation.y))
                                    let curX = max(0, min(fitW, val.location.x))
                                    let curY = max(0, min(fitH, val.location.y))
                                    let dx = curX - startX, dy = curY - startY
                                    let raw = max(abs(dx), abs(dy))
                                    let maxR = dx >= 0 ? fitW - startX : startX
                                    let maxD = dy >= 0 ? fitH - startY : startY
                                    let sz = min(raw, maxR, maxD)
                                    guard sz >= 24 else { return }
                                    let lx = dx >= 0 ? startX : startX - sz
                                    let ty = dy >= 0 ? startY : startY - sz
                                    draft = NormalizedCrop(x: lx / fitW, y: ty / fitH, w: sz / fitW, h: sz / fitH)
                                }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Start screen broadcast first so AlgoChess can capture a live frame.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxHeight: .infinity)
                }

                HStack(spacing: 8) {
                    Button("Auto-detect") {
                        if let cg = vm.liveScreenImage?.cgImage, let det = BoardDetector.detect(in: cg) {
                            draft = det.crop
                            note = "Board detected! Verify the 8×8 grid, then tap Accept."
                        } else {
                            note = "No clear board found yet — switch to your chess app or drag manually."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 169/255, green: 236/255, blue: 200/255))
                    .foregroundColor(Color(red: 16/255, green: 39/255, blue: 25/255))

                    Button("↑") { draft = NormalizedCrop(x: draft.x, y: draft.y - 0.01, w: draft.w, h: draft.h) }.buttonStyle(.bordered)
                    Button("↓") { draft = NormalizedCrop(x: draft.x, y: draft.y + 0.01, w: draft.w, h: draft.h) }.buttonStyle(.bordered)
                    Button("←") { draft = NormalizedCrop(x: draft.x - 0.01, y: draft.y, w: draft.w, h: draft.h) }.buttonStyle(.bordered)
                    Button("→") { draft = NormalizedCrop(x: draft.x + 0.01, y: draft.y, w: draft.w, h: draft.h) }.buttonStyle(.bordered)
                    Button("−") { draft = NormalizedCrop(x: draft.x + 0.005, y: draft.y + 0.005, w: draft.w - 0.01, h: draft.h - 0.01) }.buttonStyle(.bordered)
                    Button("+") { draft = NormalizedCrop(x: draft.x - 0.005, y: draft.y - 0.005, w: draft.w + 0.01, h: draft.h + 0.01) }.buttonStyle(.bordered)
                }
                .padding(.bottom, 8)
            }
            .navigationTitle("Select Chess Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Accept") {
                        vm.applyCrop(draft)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
