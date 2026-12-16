import atexit
from pathlib import Path
from flask import Flask, request, jsonify, send_from_directory
import board_ui

root = Path(__file__).resolve().parent
if not board_ui.style:
    raise RuntimeError('Round 119 model files are required')

board_ui.start_engine(use_style=True)
atexit.register(board_ui.stop_engine)

app = Flask(__name__, static_folder='dist', static_url_path='')


@app.after_request
def set_cache_headers(response):
    if request.path in ('/move', '/health'):
        response.headers['Cache-Control'] = 'no-store'
    elif request.path.startswith('/vendor/'):
        response.headers['Cache-Control'] = 'public, max-age=86400'
    else:
        response.headers['Cache-Control'] = 'no-cache'
    return response


@app.get('/')
def index():
    return send_from_directory(root / 'dist', 'index.html')


@app.get('/health')
def health():
    return jsonify(
        ok=board_ui.engine is not None and board_ui.engine.poll() is None,
        mode='V5 + Round 119',
    )


@app.post('/move')
def move():
    if request.content_length is not None and request.content_length > 1024:
        return jsonify(error='Invalid request size'), 400
    raw = request.get_data(cache=True)
    if not 0 < len(raw) <= 1024:
        return jsonify(error='Invalid request size'), 400
    payload = request.get_json(silent=True)
    if payload is None:
        return jsonify(error='Invalid JSON payload'), 400
    try:
        return jsonify(board_ui.solve(payload))
    except Exception as e:
        return jsonify(error=str(e)), 400
