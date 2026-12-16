#!/usr/bin/env python3
"""Pack exact RoChess on_squares (light & dark) + transparent RGBA templates into ios/Resources/pieces.bin.

Matches /home/hmad/Desktop/chess/detector.py exactly, scaled cleanly to CELL=44 (board=352x352)
so iOS runs exact 2-stage TM_CCOEFF_NORMED (on_squares + masked transparent) in ~12-18ms.

Binary format (little-endian):
  magic:  b'RC44' (4 bytes)
  count:  uint32 (12)
  cell:   uint32 (44)
  cropW:  uint32 (34)  # matches detector.py 52/66 of cell
  cropH:  uint32 (40)  # matches detector.py 60/66 of cell
  For each of 12 pieces (K, Q, R, B, N, P, k, q, r, b, n, p):
    symbol: char (1 byte)
    tw:     uint8 (transparent template width <= 44)
    th:     uint8 (transparent template height <= 44)
    pad:    uint8 (0)
    light_rgb: cropW * cropH * 3 bytes (R, G, B)
    dark_rgb:  cropW * cropH * 3 bytes (R, G, B)
    trans_rgba: tw * th * 4 bytes (R, G, B, A)
"""
import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
TRANS_DIR = ROOT / 'ios' / 'Resources' / 'pieces'
ONSQ_DIR = ROOT / 'ios' / 'Resources' / 'pieces_on_squares'
OUT_FILE = ROOT / 'ios' / 'Resources' / 'pieces.bin'

PIECE_SPECS = [
    ('K', 'white_king'),
    ('Q', 'white_queen'),
    ('R', 'white_rook'),
    ('B', 'white_bishop'),
    ('N', 'white_knight'),
    ('P', 'white_pawn'),
    ('k', 'black_king'),
    ('q', 'black_queen'),
    ('r', 'black_rook'),
    ('b', 'black_bishop'),
    ('n', 'black_knight'),
    ('p', 'black_pawn'),
]

CELL = 44
REF_CELL = 66.0
# In detector.py: tl[3:63, 7:59] -> 60 tall x 52 wide inside 66x66 => scaled by 44/66 = 40 tall x 34 wide!
CROP_X0 = 5
CROP_Y0 = 2
CROP_W = 34
CROP_H = 40


def main():
    out = bytearray()
    out.extend(b'RC44')
    out.extend(struct.pack('<IIII', len(PIECE_SPECS), CELL, CROP_W, CROP_H))

    for sym, stem in PIECE_SPECS:
        im_l = Image.open(ONSQ_DIR / f'{stem}_light.png').convert('RGB').resize((CELL, CELL), Image.Resampling.LANCZOS)
        im_d = Image.open(ONSQ_DIR / f'{stem}_dark.png').convert('RGB').resize((CELL, CELL), Image.Resampling.LANCZOS)
        crop_l = im_l.crop((CROP_X0, CROP_Y0, CROP_X0 + CROP_W, CROP_Y0 + CROP_H)).tobytes()
        crop_d = im_d.crop((CROP_X0, CROP_Y0, CROP_X0 + CROP_W, CROP_Y0 + CROP_H)).tobytes()

        im_t = Image.open(TRANS_DIR / f'{stem}.png').convert('RGBA')
        tw = max(8, min(CELL, round(im_t.width * CELL / REF_CELL)))
        th = max(8, min(CELL, round(im_t.height * CELL / REF_CELL)))
        res_t = im_t.resize((tw, th), Image.Resampling.LANCZOS).tobytes()

        assert len(crop_l) == CROP_W * CROP_H * 3
        assert len(crop_d) == CROP_W * CROP_H * 3
        assert len(res_t) == tw * th * 4

        out.extend(struct.pack('<cBBB', sym.encode('ascii'), tw, th, 0))
        out.extend(crop_l)
        out.extend(crop_d)
        out.extend(res_t)
        print(f'  {sym} ({stem}): on_sq={CROP_W}x{CROP_H}, trans={tw}x{th}')

    OUT_FILE.write_bytes(out)
    print(f'Exported {OUT_FILE} ({len(out)} bytes)')


if __name__ == '__main__':
    main()
