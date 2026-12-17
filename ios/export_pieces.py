#!/usr/bin/env python3
"""Pack dual-bank templates into ios/Resources/pieces.bin (magic RC45):
  Bank 0 (RoChess):       exact on_squares (light & dark) + transparent RGBA (detector.py)
  Bank 1 (Chess.com Neo): transparent RGBA (auto-selected on Chess.com / non-RoChess boards)

Binary format (little-endian):
  magic:      b'RC45' (4 bytes)
  count:      uint32 (12)
  cell:       uint32 (44)
  cropW:      uint32 (34)  # matches detector.py 52/66 of cell
  cropH:      uint32 (40)  # matches detector.py 60/66 of cell
  extraBanks: uint32 (1)   # number of transparent-only extra banks following Bank 0

  Bank 0 (12 entries):
    symbol:     char (1 byte)
    tw:         uint8 (transparent width <= 44)
    th:         uint8 (transparent height <= 44)
    pad:        uint8 (0)
    light_rgb:  cropW * cropH * 3 bytes (R, G, B)
    dark_rgb:   cropW * cropH * 3 bytes (R, G, B)
    trans_rgba: tw * th * 4 bytes (R, G, B, A)

  Each Extra Bank (12 entries):
    symbol:     char (1 byte)
    tw:         uint8
    th:         uint8
    pad:        uint8 (0)
    trans_rgba: tw * th * 4 bytes (R, G, B, A)
"""
import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RO_TRANS_DIR = ROOT / 'ios' / 'Resources' / 'pieces'
RO_ONSQ_DIR = ROOT / 'ios' / 'Resources' / 'pieces_on_squares'
CC_TRANS_DIR = ROOT / 'ios' / 'Resources' / 'pieces_chesscom'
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
CROP_X0 = 5
CROP_Y0 = 2
CROP_W = 34
CROP_H = 40


def pack_trans_rgba(path: Path):
    im_t = Image.open(path).convert('RGBA')
    tw = max(8, min(CELL, round(im_t.width * CELL / REF_CELL)))
    th = max(8, min(CELL, round(im_t.height * CELL / REF_CELL)))
    res_t = im_t.resize((tw, th), Image.Resampling.LANCZOS).tobytes()
    assert len(res_t) == tw * th * 4
    return tw, th, res_t


def main():
    extra_dirs = [CC_TRANS_DIR] if CC_TRANS_DIR.is_dir() else []
    out = bytearray()
    out.extend(b'RC45')
    out.extend(struct.pack('<IIIII', len(PIECE_SPECS), CELL, CROP_W, CROP_H, len(extra_dirs)))

    print('Bank 0: RoChess (on_squares + transparent)')
    for sym, stem in PIECE_SPECS:
        im_l = Image.open(RO_ONSQ_DIR / f'{stem}_light.png').convert('RGB').resize((CELL, CELL), Image.Resampling.LANCZOS)
        im_d = Image.open(RO_ONSQ_DIR / f'{stem}_dark.png').convert('RGB').resize((CELL, CELL), Image.Resampling.LANCZOS)
        crop_l = im_l.crop((CROP_X0, CROP_Y0, CROP_X0 + CROP_W, CROP_Y0 + CROP_H)).tobytes()
        crop_d = im_d.crop((CROP_X0, CROP_Y0, CROP_X0 + CROP_W, CROP_Y0 + CROP_H)).tobytes()
        tw, th, res_t = pack_trans_rgba(RO_TRANS_DIR / f'{stem}.png')

        assert len(crop_l) == CROP_W * CROP_H * 3
        assert len(crop_d) == CROP_W * CROP_H * 3
        out.extend(struct.pack('<cBBB', sym.encode('ascii'), tw, th, 0))
        out.extend(crop_l)
        out.extend(crop_d)
        out.extend(res_t)
        print(f'  {sym} ({stem}): on_sq={CROP_W}x{CROP_H}, trans={tw}x{th}')

    for idx, edir in enumerate(extra_dirs, start=1):
        print(f'Bank {idx}: {edir.name} (transparent)')
        for sym, stem in PIECE_SPECS:
            tw, th, res_t = pack_trans_rgba(edir / f'{stem}.png')
            out.extend(struct.pack('<cBBB', sym.encode('ascii'), tw, th, 0))
            out.extend(res_t)
            print(f'  {sym} ({stem}): trans={tw}x{th}')

    OUT_FILE.write_bytes(out)
    print(f'Exported {OUT_FILE} ({len(out)} bytes)')


if __name__ == '__main__':
    main()
