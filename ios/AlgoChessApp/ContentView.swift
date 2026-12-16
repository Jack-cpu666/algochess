import SwiftUI

struct ContentView: View {
    @StateObject private var vm = AppViewModel()
    @State private var fenDraft = ""
    @State private var showFenEditor = false

    private let accent = Color(red: 169/255, green: 236/255, blue: 200/255)
    private let bg = Color(red: 16/255, green: 20/255, blue: 22/255)
    private let card = Color(red: 27/255, green: 32/255, blue: 35/255)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Header
                HStack {
                    Text("♞ AlgoChess")
                        .font(.title2.bold())
                        .foregroundColor(accent)
                    Spacer()
                    Text(vm.mode)
                        .font(.caption.monospaced())
                        .foregroundColor(Color(red: 1, green: 206/255, blue: 150/255))
                }
                .padding(.horizontal, 4)

                // Best Move + Floating Pop-up (Board Only PiP) + Direct ReplayKit Screen Share
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("EMBER V5 / NEXT MOVE")
                                .font(.caption2.monospaced().bold())
                                .foregroundColor(accent)
                            Text(vm.san)
                                .font(.system(size: 40, weight: .bold))
                                .foregroundColor(accent)
                            if !vm.movePathText.isEmpty {
                                Text(vm.movePathText)
                                    .font(.headline.monospaced())
                                    .foregroundColor(.white)
                            }
                        }
                        Spacer()
                        VStack(spacing: 8) {
                            // Native Discord-style iOS full-screen broadcast picker
                            HStack(spacing: 6) {
                                BroadcastPickerView(preferredExtensionBundleID: "com.algochess.app.broadcast")
                                    .frame(width: 36, height: 36)
                                Text(vm.broadcastActive ? "Live" : "Share")
                                    .font(.subheadline.bold())
                                    .foregroundColor(Color(red: 16/255, green: 39/255, blue: 25/255))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                            Button(vm.pip.isPiPActive ? "Close Pop-up" : "Pop-up Board") {
                                vm.pip.togglePiP()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 44/255, green: 51/255, blue: 54/255))
                        }
                    }

                    Text(vm.statusNote)
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    if !vm.pip.pipStatus.isEmpty {
                        Text(vm.pip.pipStatus)
                            .font(.caption)
                            .foregroundColor(accent)
                    }
                }
                .padding()
                .background(card)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Main Interactive Analysis Board
                VStack(spacing: 12) {
                    ChessBoardView(
                        fen: vm.fen,
                        flipped: vm.flipped,
                        bestMove: vm.bestMove,
                        selectedSquare: vm.selectedSquare,
                        legalTargets: vm.legalTargetsForSelected,
                        onTapSquare: vm.tapSquare
                    )

                    if !vm.pendingPromotions.isEmpty {
                        HStack {
                            Text("Promote:")
                                .font(.caption.bold())
                            ForEach(vm.pendingPromotions, id: \.uci) { opt in
                                Button(String(opt.uci.suffix(1)).uppercased()) {
                                    vm.commitMove(opt)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(accent)
                                .foregroundColor(.black)
                            }
                        }
                    }

                    HStack {
                        Button(vm.turnText) { vm.toggleSideToMove() }
                            .font(.subheadline.bold())
                            .buttonStyle(.bordered)
                        Spacer()
                        Button("⇅ Flip") { vm.flipBoard() }.buttonStyle(.bordered)
                        Button("Undo") { vm.undoMove() }.buttonStyle(.bordered)
                        Button("New") { vm.resetGame() }.buttonStyle(.bordered)
                    }
                }
                .padding()
                .background(card)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Live Screenshared Board Preview & PiP Host (required on-screen for iOS PiP)
                VStack(alignment: .leading, spacing: 10) {
                    Text("LIVE BOARD & POP-UP PREVIEW (512×512)")
                        .font(.caption2.monospaced().bold())
                        .foregroundColor(accent)

                    PiPHostView(displayLayer: vm.pip.displayLayer)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15), lineWidth: 1))
                        .frame(maxWidth: .infinity)

                    if vm.liveBoardImage == nil {
                        Text("Tap Share above → AlgoChess Screen → Start Broadcast. Then switch to your chess app and tap Select Board.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }

                    HStack(spacing: 8) {
                        Button("Select Board") {
                            vm.showCropSheet = true
                        }
                        .buttonStyle(.bordered)

                        Button("Scan Now") {
                            vm.scanLiveBoardNow()
                        }
                        .buttonStyle(.bordered)
                        .disabled(vm.liveBoardImage == nil)

                        Button(vm.trackingActive ? "Pause Scan" : "Live Scan") {
                            vm.toggleTracking()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .foregroundColor(Color(red: 16/255, green: 39/255, blue: 25/255))
                        .disabled(vm.crop == nil)
                    }
                }
                .padding()
                .background(card)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // FEN loader
                DisclosureGroup("Load FEN position", isExpanded: $showFenEditor) {
                    VStack(spacing: 8) {
                        TextField("FEN string", text: $fenDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button("Apply FEN") {
                            vm.loadFEN(fenDraft)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .foregroundColor(.black)
                    }
                    .padding(.top, 8)
                }
                .padding()
                .background(card)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding()
        }
        .background(bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { fenDraft = vm.fen }
        .onChange(of: vm.fen) { newValue in fenDraft = newValue }
        .sheet(isPresented: $vm.showCropSheet) {
            BoardCropView(vm: vm)
        }
    }
}
