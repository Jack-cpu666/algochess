#!/usr/bin/env python3
"""Pack the 12 transparent RGBA piece templates centered in 32x32 cells into ios/Resources/pieces.bin.

Binary format (little-endian):
  magic:  b'PC32' (4 bytes)
  count:  uint32 (12)
  cell:   uint32 (32)
  For each of 12 pieces (K, Q, R, B, N, P, k, q, r, b, n, p):
    symbol: char (1 byte)
    pad:    3 bytes (0)
    rgba:   32 * 32 * 4 bytes (R, G, B, A), centered just like the 66x66 reference square
"""
import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
PIECES_DIR = ROOT / 'ios' / 'Resources' / 'pieces'
OUT_FILE = ROOT / 'ios' / 'Resources' / 'pieces.bin'

PIECE_SPECS = [
    ('K', 'white_king.png'),
    ('Q', 'white_queen.png'),
    ('R', 'white_rook.png'),
    ('B', 'white_bishop.png'),
    ('N', 'white_knight.png'),
    ('P', 'white_pawn.png'),
    ('k', 'black_king.png'),
    ('q', 'black_queen.png'),
    ('r', 'black_rook.png'),
    ('b', 'black_bishop.png'),
    ('n', 'black_knight.png'),
    ('p', 'black_pawn.png'),
]

CELL = 32
REF_CELL = 66.0


def main():
    out = bytearray()
    out.extend(b'PC32')
    out.extend(struct.pack('<II', len(PIECE_SPECS), CELL))

    for sym, fname in PIECE_SPECS:
        path = PIECES_DIR / fname
        im = Image.open(path).convert('RGBA')
        tw = max(8, min(CELL, round(im.width * CELL / REF_CELL)))
        th = max(8, min(CELL, round(im.height * CELL / REF_CELL)))
        resized = im.resize((tw, th), Image.Resampling.LANCZOS)
        canvas = Image.new('RGBA', (CELL, CELL), (0, 0, 0, 0))
        ox = (CELL - tw) // 2
        oy = (CELL - th) // 2
        canvas.paste(resized, (ox, oy), resized)
        raw = canvas.tobytes()
        assert len(raw) == CELL * CELL * 4
        out.extend(struct.pack('<cBBB', sym.encode('ascii'), 0, 0, 0))
        out.extend(raw)
        print(f'  {sym} ({fname}): {im.size} -> {tw}x{th} centered at ({ox},{oy})')

    OUT_FILE.write_bytes(out)
    print(f'Exported {OUT_FILE} ({len(out)} bytes)')


if __name__ == '__main__':
    main()
