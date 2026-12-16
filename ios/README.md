# AlgoChess Native iOS App (100% On-Device)

Runs **Ember V5 (C++17)** + your trained **Round 119 neural network** (`Resources/round119.bin`, 242 KB) completely offline on iPhone, with:

- **Direct iOS full-screen broadcast** via ReplayKit (`AlgoChessBroadcast` extension — just like Discord, no VDO.Ninja needed)
- **Board-only floating Picture-in-Picture pop-up** (`512×512` live cropped board + move arrow, no extra UI)
- **Live cropped board preview**, **auto-detect board**, manual drag/nudge crop selector, flip, undo, FEN loader, tap-to-move, and pawn promotion picker

## Option 1: Build with GitHub Actions (No Mac Needed)

1. Push this repository to GitHub.
2. Open the **Actions** tab → **Build Native iOS App (.ipa)** → **Run workflow** (or push any change under `ios/`).
3. Download the **`AlgoChess-unsigned-ipa`** artifact (`AlgoChess-unsigned.ipa`).
4. Install on your iPhone using **Sideloadly**, **AltStore**, or **SideStore** (note: both the main app and the `AlgoChessBroadcast` extension require the same App Group `group.com.algochess.shared` when signing).

## Option 2: Build with Xcode on a Mac

```bash
python3 ios/export_model.py
brew install xcodegen
cd ios && xcodegen generate
open AlgoChess.xcodeproj
```

In Xcode, select your Apple Developer Team under **Signing & Capabilities** for both the `AlgoChess` and `AlgoChessBroadcast` targets, verify the App Group `group.com.algochess.shared` is enabled on both, and press **Run** onto your iPhone.
