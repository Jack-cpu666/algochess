import os,subprocess,sys
from pathlib import Path
from flask import Flask,request,jsonify,send_from_directory
import board_ui
root=Path(__file__).resolve().parent
if not board_ui.style:
    raise RuntimeError('Round 119 model files are required')
board_ui.engine=subprocess.Popen([sys.executable,'-u',str(root/'style.py')],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
board_ui.ask('isready','readyok')
app=Flask(__name__,static_folder='dist',static_url_path='')
@app.get('/')
def index(): return send_from_directory(root/'dist','index.html')
@app.get('/health')
def health(): return jsonify(ok=board_ui.engine.poll() is None,mode='V5 + Round 119')
@app.post('/move')
def move():
    if request.content_length is None or request.content_length>1024:
        return jsonify(error='Invalid request size'),400
    try: return jsonify(board_ui.solve(request.get_json()))
    except Exception as e: return jsonify(error=str(e)),400
