#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Tapes for atom_boot.sh and atom_tape.sh, nobody's software. usage: tb/de25/atom_tapes.py DIR          tape.uef, tape.uef.gz, tape.csw
#                                                                    tb/de25/atom_tapes.py DIR SEED     random files, for the tape bench
import gzip
import os
import random
import struct
import subprocess
import sys
D, SEED = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else None
r = random.Random(SEED)


def block(name, n, last, load, ex, data, bad=False, flag=None):
    f = flag if flag is not None else (0 if last else 0x80) | 0x40 | (0x20 if n else 0)
    b = b'****' + name + b'\r' + bytes([f, n >> 8, n & 255, len(data) - 1, ex >> 8, ex & 255, load >> 8, load & 255]) + data
    return b + bytes([(sum(b) + bad) & 255])


def chunk(i, d):
    return struct.pack('<HI', i, len(d)) + d


def tape(files):
    out = b'UEF File!\0\n\0'
    for name, load, ex, data, kw in files:
        k = [data[i:i + 256] for i in range(0, len(data), 256)]
        for n, d in enumerate(k):
            out += chunk(0x110, struct.pack('<H', kw.get('tone', 600 if n == 0 else 200)))
            b = block(name, n, n == len(k) - 1, load + 256 * n, ex, d, kw.get('bad', False), kw.get('flag'))
            cut = kw.get('cut', len(b))
            out += chunk(0x100, b[:cut]) + (chunk(0x112, struct.pack('<H', 30)) if cut < len(b) else b'')
            out += chunk(0x100, b[cut:]) if cut < len(b) else b''
        out += chunk(0x112, struct.pack('<H', 300))
    return out


def basic(*lines):
    return b''.join(b'\r' + bytes([n >> 8, n & 255]) + t for n, t in lines) + b'\r\xff'


if SEED is None:
    rem = [(20 + 10 * i, b'REM ' + bytes([65 + i % 26]) * 40) for i in range(6)]
    t = tape([(b'ONE', 0x2900, 0xC2B2, basic((10, b'P."TAPE ONE"\''), *rem), {'tone': 2400}),
              (b'TWO', 0x2900, 0xC2B2, basic((10, b'P."TAPE TWO"\'')), {'flag': 0xC0}),
              (b'CODE', 0x3000, 0x3000, bytes(range(256)) * 2, {})])
else:
    fs = []
    for i in range(r.randrange(1, 22)):
        fs.append((bytes(r.choice(b'ABCDEFGH0123.') for _ in range(r.randrange(1, 14))), r.randrange(0x2800, 0x9000), r.randrange(65536),
                   bytes(r.choice((42, 13, r.randrange(256))) for _ in range(r.randrange(1, 900))),
                   {'bad': r.random() < .1, **({'flag': 0xC0} if r.random() < .4 else {}), **({'cut': r.randrange(20, 40)} if r.random() < .2 else {})}))
        if r.random() < .15:
            fs.append(fs[-1])
    t = tape(fs)
b = os.path.join(D, 'tape')
open(b + '.uef', 'wb').write(t)
open(b + '.uef.gz', 'wb').write(gzip.compress(t, mtime=0))
for m, n in ((), 'csw'), (('--rle',), 'rle.csw'), (('--v1',), 'v1.csw'):
    subprocess.run([sys.executable, '-I', os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../tools/uef2csw.py'), b + '.uef', b + '.' + n, *m], check=True)
print('atom_tapes: %d bytes, %d files' % (len(t), t.count(b'****')))
