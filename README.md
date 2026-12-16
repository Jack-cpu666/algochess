# AlgoChess

This standalone web edition replaces the screen capture window with a browser tab. It uses your original Ember V5 search and style adapter. No Stockfish dependency.

## First launch

Use desktop Chrome or Edge, Python 3.10+ with pip, and g++ with C++17 support (MinGW-w64 on Windows). Linux also needs python3-venv. Extract everything. Keep your own trusted ZeroChess-Upload.ipynb and zero-round-000000119.npz together on Desktop/gghjfgfhj or next to board_ui.py. The adapter executes the inference section of that notebook. Never use an untrusted notebook. Keep both files private. ZERO_NOTEBOOK and ZERO_CHECKPOINT override the paths.

Run bash Start.sh on Linux or Start.cmd on Windows. Alternatively run python -m pip install -r requirements.txt and python board_ui.py. Leave the terminal running. The localhost page opens automatically. The private hosted page can use the same engine with local network permission. If the browser blocks this use http://127.0.0.1:8765/ directly. Check the mode indicator. Only the Round 119 mode uses the style bonuses. Plain V5 remains available without the model.

## Tracking

Start with the initial position or paste an exact FEN. Flip the analysis board if Black is at the bottom. Share a different tab or window and drag tightly around its board. Check the preview and press Track moves before moving. Keep both tabs visible. Wait for the position to update after each move. The app detects changed squares and matches one legal move at a time. It cannot identify arbitrary positions from a screenshot. Fast sequences, highlights, animations and low contrast may confuse it. Pause and load the correct FEN for promotions or missed moves. The FEN alone cannot establish repetition history. Use only where assistance is allowed.

## Tests

After building, run python tests.py on Linux. Run python screen_test.py with Playwright and Chromium installed while board_ui.py is running. Set CHROMIUM to override the executable.

## Cloud Run

The Dockerfile builds the original Ember V5 binary and starts a single shared engine with the Round 119 adapter. The website calls the same server. Deploy the repository source on Cloud Run using port 8080, 1 CPU, 1 GiB RAM, minimum instances 0, maximum instances 1 and request concurrency 4. Keep authentication required until application access control is configured. Hosting charges depend on usage. The checkpoint and notebook are included for this private deployment.

Round 119 training metadata records policy samples from winning or drawing Stockfish moves during rounds 117–119. This model is used solely as the requested V5 style guide.

The iPhone floating preview remains unfinished. This deployment setup adds hosted engine support.

## Native iPhone screen input

The iPhone can now publish a native screen broadcast using the free VDO.Ninja App Store app. Start SCREEN mode, select VDO.Ninja in Apple's broadcast picker, and copy the normal VDO.Ninja viewer link. Paste it into AlgoChess's iPhone native broadcast section and connect. Keep WHIP mode off. The broadcast supports background capture independently of Safari. Select the board, load the correct FEN if needed, enable tracking and open Picture in Picture. Native phone behavior still requires on-device verification.

Video uses VDO.Ninja signaling and encrypted WebRTC transport, including relay infrastructure when required by the network. Treat the viewer link as a private viewing credential. The receiver does not store that link. Disconnecting AlgoChess does not stop the native broadcast in the phone app.

## Third-party video transport

The unmodified VDO.Ninja SDK 1.6.2 is included under dist/vendor, with its MPL-2.0 license and original source. Source and documentation are available at https://github.com/steveseguin/ninjasdk and https://sdk.vdo.ninja/. It handles media transport only and provides no Ember chess logic, weights or analysis.
