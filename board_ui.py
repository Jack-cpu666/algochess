"""Local-only AlgoChess service for Ember V5."""
from pathlib import Path
import hashlib
import json
import mimetypes
import os
import subprocess
import sys
import tempfile
import threading
import urllib.parse
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import chess

root = Path(__file__).resolve().parent
dist_root = (root / 'dist').resolve()
local = 'http://127.0.0.1:8765'
site = 'https://algochess-ember.ahmadullaheshan01.chatgpt.site'
home = Path.home() / 'Desktop' / 'gghjfgfhj'
ALLOWED_HOSTS = {'127.0.0.1:8765', 'localhost:8765'}
ALLOWED_ORIGINS = {site, 'http://127.0.0.1:8765', 'http://localhost:8765'}
MODEL_SHA256 = '13045356950e3281712d35ce64c0d55a520e35efd4d0a63dc5055b13c4560164'
MIME_TYPES = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'application/javascript; charset=utf-8',
    '.mjs': 'application/javascript; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.svg': 'image/svg+xml',
    '.txt': 'text/plain; charset=utf-8',
    '.png': 'image/png',
    '.ico': 'image/x-icon',
}


def _assemble_model_checkpoint():
    """Assemble zero-round-000000119.npz from bundled model/part* chunks if needed."""
    target = root / 'zero-round-000000119.npz'
    if target.is_file():
        return target
    model_dir = root / 'model'
    if not model_dir.is_dir():
        return None
    parts = sorted(
        (p for p in model_dir.glob('part*') if p.is_file()),
        key=lambda p: (int(p.name[4:]) if p.name[4:].isdigit() else 9999, p.name),
    )
    if not parts:
        return None
    hasher = hashlib.sha256()
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(dir=root, prefix='.zero-ckpt-', delete=False) as tmp:
            tmp_path = Path(tmp.name)
            for part in parts:
                chunk = part.read_bytes()
                hasher.update(chunk)
                tmp.write(chunk)
        if hasher.hexdigest() != MODEL_SHA256:
            tmp_path.unlink(missing_ok=True)
            return None
        tmp_path.replace(target)
        return target
    except OSError:
        if tmp_path is not None:
            tmp_path.unlink(missing_ok=True)
        return None


def _resolve_asset(var, name):
    if var in os.environ:
        return os.environ[var]
    if (root / name).is_file():
        path = root / name
    elif (home / name).is_file():
        path = home / name
    elif name == 'zero-round-000000119.npz':
        assembled = _assemble_model_checkpoint()
        path = assembled if assembled is not None else (root / name)
    else:
        path = home / name
    os.environ[var] = str(path)
    return str(path)


_resolve_asset('ZERO_NOTEBOOK', 'ZeroChess-Upload.ipynb')
_resolve_asset('ZERO_CHECKPOINT', 'zero-round-000000119.npz')

style = all(Path(os.environ[v]).is_file() for v in ('ZERO_NOTEBOOK', 'ZERO_CHECKPOINT'))
binary = root / ('ember.exe' if os.name == 'nt' else 'ember')
lock = threading.Lock()
engine = None
_engine_command = None


def ensure_binary():
    source = root / 'Ember.cpp'
    if binary.exists() and (not source.exists() or binary.stat().st_mtime >= source.stat().st_mtime):
        return
    if not source.exists():
        raise FileNotFoundError(f'Ember binary not found at {binary} and source {source} is missing')
    subprocess.run(
        ['g++', '-O3', '-std=c++17', str(source), '-o', str(binary)],
        check=True,
    )


def start_engine(use_style=None):
    global engine, _engine_command
    if use_style is None:
        use_style = style
    if use_style and not style:
        raise RuntimeError('Round 119 model files are required')
    ensure_binary()
    _engine_command = [sys.executable, '-u', str(root / 'style.py')] if use_style else [str(binary)]
    stop_engine()
    engine = subprocess.Popen(
        _engine_command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    )
    ask('isready', 'readyok')
    return engine


def stop_engine():
    global engine
    proc = engine
    engine = None
    if proc is None:
        return
    try:
        if proc.stdin and not proc.stdin.closed:
            if proc.poll() is None:
                try:
                    print('quit', file=proc.stdin, flush=True)
                except OSError:
                    pass
            proc.stdin.close()
    except OSError:
        pass
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()


def _ensure_engine_alive():
    global engine
    if engine is not None and engine.poll() is None:
        return
    if _engine_command is None:
        start_engine(use_style=style)
        return
    stop_engine()
    engine = subprocess.Popen(
        _engine_command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    )
    ask('isready', 'readyok')


def ask(line, end):
    if engine is None or engine.stdin is None or engine.stdout is None:
        raise RuntimeError('Engine is not running.')
    print(line, file=engine.stdin, flush=True)
    for reply in engine.stdout:
        if reply.startswith(end):
            return reply.strip()
    raise RuntimeError('Engine stopped. Check the launcher terminal.')


def solve(data):
    if not isinstance(data, dict) or not isinstance(data.get('fen'), str) or not data['fen'].strip():
        raise ValueError('Request must include a valid FEN string.')
    board = chess.Board(data['fen'].strip())
    if not board.is_valid():
        raise ValueError('Invalid position. Check kings, castling and side to move.')
    moves = {}
    for move in list(board.legal_moves):
        board.push(move)
        moves[move.uci()] = board.fen()
        board.pop()
    result = dict(
        mode='V5 + Round 119' if style else 'V5 only · model missing',
        moves=moves,
        fen=board.fen(),
    )
    outcome = board.outcome(claim_draw=True)
    if outcome is not None:
        result['end'] = outcome.termination.name.replace('_', ' ').title()
    elif not moves:
        result['end'] = 'Checkmate' if board.is_check() else 'Stalemate'
    else:
        with lock:
            _ensure_engine_alive()
            try:
                print('position fen ' + board.fen(), file=engine.stdin, flush=True)
                parts = ask('go movetime 500', 'bestmove ').split()
            except (OSError, RuntimeError):
                # Restart engine once on unexpected crash / broken pipe.
                stop_engine()
                _ensure_engine_alive()
                print('position fen ' + board.fen(), file=engine.stdin, flush=True)
                parts = ask('go movetime 500', 'bestmove ').split()
            best = parts[1] if len(parts) > 1 else ''
        if best in moves:
            result.update(best=best, san=board.san(board.parse_uci(best)))
        else:
            fallback = next(iter(moves))
            result.update(best=fallback, san=board.san(board.parse_uci(fallback)))
    return result


class Handler(BaseHTTPRequestHandler):
    def allowed(self):
        host = self.headers.get('Host', '')
        origin = self.headers.get('Origin')
        if host not in ALLOWED_HOSTS:
            return False
        if origin is not None and origin not in ALLOWED_ORIGINS:
            return False
        return True

    def respond(self, body, kind='application/json; charset=utf-8', status=200, cache='no-store'):
        origin = self.headers.get('Origin')
        allow_origin = origin if origin in ALLOWED_ORIGINS else local
        self.send_response(status)
        self.send_header('Access-Control-Allow-Origin', allow_origin)
        self.send_header('Vary', 'Origin')
        self.send_header('Access-Control-Allow-Private-Network', 'true')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', cache)
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        if self.allowed():
            self.respond(b'', kind='text/plain; charset=utf-8', status=204)
        else:
            self.send_error(403)

    def do_GET(self):
        if not self.allowed():
            return self.send_error(403)
        path = urllib.parse.urlsplit(self.path).path
        if path == '/health':
            payload = json.dumps({
                'ok': engine is not None and engine.poll() is None,
                'mode': 'V5 + Round 119' if style else 'V5 only · model missing',
            }).encode()
            return self.respond(payload)
        rel = 'index.html' if path in ('', '/') else path.lstrip('/')
        target = (dist_root / rel).resolve()
        if not target.is_relative_to(dist_root) or not target.is_file():
            return self.send_error(404)
        ext = target.suffix.lower()
        kind = MIME_TYPES.get(ext) or mimetypes.guess_type(str(target))[0] or 'application/octet-stream'
        cache = 'public, max-age=86400' if rel.startswith('vendor/') else 'no-cache'
        return self.respond(target.read_bytes(), kind=kind, cache=cache)

    def do_POST(self):
        if not self.allowed():
            return self.send_error(403)
        path = urllib.parse.urlsplit(self.path).path
        if path != '/move':
            return self.send_error(404)
        if self.headers.get_content_type() != 'application/json':
            return self.respond(json.dumps({'error': 'Content-Type must be application/json'}).encode(), status=400)
        try:
            raw_len = self.headers.get('Content-Length')
            if raw_len is None:
                raise ValueError('Missing Content-Length')
            size = int(raw_len)
            if not 0 < size <= 1024:
                raise ValueError('Invalid request size')
            payload = json.loads(self.rfile.read(size).decode('utf-8'))
            answer = solve(payload)
            return self.respond(json.dumps(answer).encode(), status=200)
        except Exception as err:
            return self.respond(json.dumps({'error': str(err)}).encode(), status=400)


if __name__ == '__main__':
    server = ThreadingHTTPServer(('127.0.0.1', 8765), Handler)
    print('Round 119 enabled' if style else 'Model files missing. Running plain V5.', local, flush=True)
    try:
        start_engine(use_style=style)
        if '--no-browser' not in sys.argv:
            webbrowser.open(local)
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        stop_engine()
        server.server_close()
