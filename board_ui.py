"""Local-only AlgoChess service for Ember V5."""
from pathlib import Path
import json, os, sys, subprocess, threading, webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import chess
root=Path(__file__).resolve().parent
local='http://127.0.0.1:8765'
site='https://algochess-ember.ahmadullaheshan01.chatgpt.site'
home=Path.home()/'Desktop'/'gghjfgfhj'
for var,name in [('ZERO_NOTEBOOK','ZeroChess-Upload.ipynb'),('ZERO_CHECKPOINT','zero-round-000000119.npz')]:
    os.environ.setdefault(var,str(root/name if (root/name).exists() else home/name))
style=all(Path(os.environ[v]).is_file() for v in ('ZERO_NOTEBOOK','ZERO_CHECKPOINT'))
binary=root/('ember.exe' if os.name=='nt' else 'ember')
lock=threading.Lock()

def ask(line,end):
    print(line,file=engine.stdin,flush=True)
    for reply in engine.stdout:
        if reply.startswith(end): return reply.strip()
    raise RuntimeError('Engine stopped. Check the launcher terminal.')

def solve(data):
    board=chess.Board(data['fen'])
    if not board.is_valid(): raise ValueError('Invalid position. Check kings, castling and side to move.')
    moves={}
    for move in list(board.legal_moves):
        board.push(move)
        moves[move.uci()]=board.fen()
        board.pop()
    result=dict(mode='V5 + Round 119' if style else 'V5 only · model missing',moves=moves,fen=board.fen())
    if board.is_game_over(claim_draw=True):
        result['end']=board.outcome(claim_draw=True).termination.name.replace('_',' ').title()
    else:
        with lock:
            print('position fen '+board.fen(),file=engine.stdin)
            best=ask('go movetime 500','bestmove ').split()[1]
        result.update(best=best,san=board.san(board.parse_uci(best)))
    return result

class Handler(BaseHTTPRequestHandler):
    def allowed(self):
        return self.headers.get('Host')=='127.0.0.1:8765' and self.headers.get('Origin',local) in (site,local)
    def respond(self,body,kind='application/json',status=200):
        self.send_response(status)
        self.send_header('Access-Control-Allow-Origin',self.headers.get('Origin',local))
        self.send_header('Access-Control-Allow-Private-Network','true')
        self.send_header('Access-Control-Allow-Headers','Content-Type')
        self.send_header('Access-Control-Allow-Methods','POST, OPTIONS')
        self.send_header('Content-Type',kind)
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        self.wfile.write(body)
    def do_OPTIONS(self):
        if self.allowed(): self.respond(b'')
        else: self.send_error(403)
    def do_GET(self):
        if self.allowed() and self.path=='/': self.respond((root/'dist/index.html').read_bytes(),'text/html; charset=utf-8')
        else: self.send_error(404)
    def do_POST(self):
        if not self.allowed() or self.path!='/move' or self.headers.get_content_type()!='application/json':
            return self.send_error(403)
        try:
            size=int(self.headers['Content-Length'])
            if not 0<size<1024: raise ValueError('Invalid length')
            answer=solve(json.loads(self.rfile.read(size)))
        except Exception as err: answer={'error':str(err)}
        self.respond(json.dumps(answer).encode())

if __name__=='__main__':
    server=ThreadingHTTPServer(('127.0.0.1',8765),Handler)
    if not binary.exists() or binary.stat().st_mtime<(root/'Ember.cpp').stat().st_mtime:
        subprocess.run(['g++','-O3','-std=c++17',str(root/'Ember.cpp'),'-o',str(binary)],check=True)
    command=[sys.executable,'-u',str(root/'style.py')] if style else [str(binary)]
    print('Round 119 enabled' if style else 'Model files missing. Running plain V5.',local,flush=True)
    with subprocess.Popen(command,stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as engine:
        try:
            ask('isready','readyok')
            if '--no-browser' not in sys.argv: webbrowser.open(local)
            server.serve_forever()
        finally:
            engine.stdin.close()
            server.server_close()
