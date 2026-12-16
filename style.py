"""UCI adapter for an Ember search guided by the local Round 119 checkpoint."""
import ast
import json
import os
from pathlib import Path
import subprocess
import sys

import chess
import numpy as np

root = Path(__file__).resolve().parent
desktop = Path.home() / 'Desktop' / 'gghjfgfhj'


def _default_path(name):
    return root / name if (root / name).is_file() else desktop / name


notebook = Path(os.environ.get('ZERO_NOTEBOOK', _default_path('ZeroChess-Upload.ipynb')))
checkpoint = Path(os.environ.get('ZERO_CHECKPOINT', _default_path('zero-round-000000119.npz')))
cell = ''.join(json.loads(notebook.read_text(encoding='utf-8'))['cells'][2]['source'])
core = next(
    node.args[0].value
    for node in ast.walk(ast.parse(cell))
    if isinstance(node, ast.Call)
    and isinstance(node.func, ast.Name)
    and node.func.id == 'exec'
    and node.args
    and isinstance(node.args[0], ast.Constant)
)
model = {'__name__': 'zero_inference'}
exec(core.split('# Compiled chess search.')[0], model)
model['STANDARD_PIECES'] = True
with np.load(checkpoint, allow_pickle=False) as weights:
    info = json.loads(weights['meta'].item())
    net = model['Net'](*info['shape'])
    for key in net.w:
        net.w[key] = weights['w_' + key].copy()
    net.step = info['step']
    net.pieces = model['PieceModel'](weights['piece_stats'])

board = chess.Board()


def preferences():
    legal = list(board.legal_moves)
    if not legal or board.is_game_over():
        return ''
    logits, _ = net.predict(np.stack([model['encode'](board)]))
    values = [float(logits[0, model['action'](move, board.turn)]) for move in legal]
    ranked = sorted(zip(legal, values), key=lambda pair: pair[1], reverse=True)
    preferred = model['choose'](net, board, 'Pro')
    bonuses = {move: max(1, 14 - 2 * i) for i, (move, _) in enumerate(ranked[:7])}
    if preferred is not None:
        bonuses[preferred] = 24
    return ' '.join(f'{move.uci()} {bonus}' for move, bonus in bonuses.items())


def parse_position(tokens):
    if len(tokens) < 2:
        return chess.Board()
    moves_idx = tokens.index('moves') if 'moves' in tokens else len(tokens)
    if tokens[1] == 'startpos':
        b = chess.Board()
    elif tokens[1] == 'fen':
        fen_tokens = tokens[2:moves_idx]
        b = chess.Board(' '.join(fen_tokens))
    else:
        b = chess.Board()
    if moves_idx < len(tokens):
        for move in tokens[moves_idx + 1:]:
            b.push_uci(move)
    return b


with subprocess.Popen(
    [str(Path(__file__).with_name('ember.exe' if os.name == 'nt' else 'ember'))],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    text=True,
) as engine:
    def send(message):
        print(message, file=engine.stdin, flush=True)

    for line in sys.stdin:
        tokens = line.split()
        if not tokens:
            continue
        command = tokens[0]
        if command == 'position':
            board = parse_position(tokens)
        if command == 'go':
            send('style ' + preferences())
        send(line.rstrip())
        if command == 'quit':
            break
        endings = {'uci': 'uciok', 'isready': 'readyok', 'go': 'bestmove', 'status': ''}
        if command in endings:
            for output in engine.stdout:
                print(output.rstrip(), flush=True)
                if output.startswith(endings[command]):
                    break
    engine.stdin.close()
