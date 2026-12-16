#!/usr/bin/env python3
"""Export Round 119 neural network inference weights from model/part* into ios/Resources/round119.bin.

Uses only Python stdlib (no numpy required).
Binary format (little-endian):
  magic:  b'R119' (4 bytes)
  width:  uint32 (64)
  depth:  uint32 (4)
  planes: uint32 (20)
  actions:uint32 (89)
  tensors in fixed order (float32, row-major):
    w_in   [20, 64]
    w_pos  [64, 64]
    for i in 0..depth-1:
      w_s{i} [64, 64]
      w_a{i} [64, 64]
      w_b{i} [64, 64]
    w_p    [64, 89]
    w_v    [64, 4]
    w_out  [256, 1]
"""
import ast
import hashlib
import io
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_SHA256 = '13045356950e3281712d35ce64c0d55a520e35efd4d0a63dc5055b13c4560164'


def read_npy_f32(raw_bytes):
    if raw_bytes[:6] != b'\x93NUMPY':
        raise ValueError('Not a valid .npy file')
    major = raw_bytes[6]
    if major == 1:
        hlen = int.from_bytes(raw_bytes[8:10], 'little')
        offset = 10 + hlen
        hdr = ast.literal_eval(raw_bytes[10:offset].decode('latin1'))
    elif major == 2:
        hlen = int.from_bytes(raw_bytes[8:12], 'little')
        offset = 12 + hlen
        hdr = ast.literal_eval(raw_bytes[12:offset].decode('latin1'))
    else:
        raise ValueError(f'Unsupported npy version {major}')
    if hdr['descr'] != '<f4' or hdr['fortran_order']:
        raise ValueError(f'Unexpected npy header: {hdr}')
    count = 1
    for dim in hdr['shape']:
        count *= dim
    payload = raw_bytes[offset:]
    if len(payload) != count * 4:
        raise ValueError(f'Payload size mismatch: {len(payload)} != {count * 4}')
    return hdr['shape'], payload


def main():
    ckpt = ROOT / 'zero-round-000000119.npz'
    if ckpt.is_file():
        npz_bytes = ckpt.read_bytes()
    else:
        parts = sorted(
            (p for p in (ROOT / 'model').glob('part*') if p.is_file()),
            key=lambda p: (int(p.name[4:]) if p.name[4:].isdigit() else 9999, p.name),
        )
        if not parts:
            raise FileNotFoundError('Neither zero-round-000000119.npz nor model/part* found')
        npz_bytes = b''.join(p.read_bytes() for p in parts)

    digest = hashlib.sha256(npz_bytes).hexdigest()
    if digest != EXPECTED_SHA256:
        raise RuntimeError(f'Checkpoint SHA-256 mismatch: {digest}')

    width, depth, planes, actions = 64, 4, 20, 89
    order = ['w_in.npy', 'w_pos.npy']
    for i in range(depth):
        order.extend([f'w_s{i}.npy', f'w_a{i}.npy', f'w_b{i}.npy'])
    order.extend(['w_p.npy', 'w_v.npy', 'w_out.npy'])

    out = bytearray()
    out.extend(b'R119')
    out.extend(struct.pack('<IIII', width, depth, planes, actions))

    with zipfile.ZipFile(io.BytesIO(npz_bytes)) as zf:
        for name in order:
            shape, payload = read_npy_f32(zf.read(name))
            out.extend(payload)

    dest = ROOT / 'ios' / 'Resources' / 'round119.bin'
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(out)
    print(f'Exported {dest} ({len(out)} bytes, SHA-256 verified)')


if __name__ == '__main__':
    main()
