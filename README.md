# AlgoChess

This standalone web edition replaces the screen capture window with a browser tab. It uses your original Ember V5 search and style adapter. No Stockfish dependency.

## First launch

Use desktop Chrome or Edge, Python 3.10+ with pip, and g++ with C++17 support (MinGW-w64 on Windows). Linux also needs python3-venv. Extract everything. Keep your own trusted ZeroChess-Upload.ipynb and zero-round-000000119.npz together on Desktop/gghjfgfhj or next to board_ui.py. The adapter executes the inference section of that notebook. Never use an untrusted notebook. Keep both files private. ZERO_NOTEBOOK and ZERO_CHECKPOINT override the paths.

Run bash Start.sh on Linux or Start.cmd on Windows. Alternatively run python -m pip install -r requirements.txt and python board_ui.py. Leave the terminal running. The localhost page opens automatically. The private hosted page can use the same engine with local network permission. If the browser blocks this use http://127.0.0.1:8765/ directly. Check the mode indicator. Only the Round 119 mode uses the style bonuses. Plain V5 remains available without the model.

## Tracking

Start with the initial position or paste an exact FEN. Flip the analysis board if Black is at the bottom. Share a different tab or window and drag tightly around its board. Check the preview and press Track moves before moving. Keep both tabs visible. Wait for the position to update after each move. The app detects changed squares and matches one legal move at a time. It cannot identify arbitrary positions from a screenshot. Fast sequences, highlights, animations and low contrast may confuse it. Pause and load the correct FEN for promotions or missed moves. The FEN alone cannot establish repetition history. Use only where assistance is allowed.

## Tests

After building, run python tests.py on Linux. Run python screen_test.py with Playwright and Chromium installed while board_ui.py is running. Set CHROMIUM to override the executable.
