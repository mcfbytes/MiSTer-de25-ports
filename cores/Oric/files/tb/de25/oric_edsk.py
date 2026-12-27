#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# How rtl/wd1793.sv reads the tables of an extended DSK image at mount, as a small model of its scan: upstream's text and the
# DE25-Nano's. No simulator. It counts the sectors each finds on each side, for the images in dsk/ (de25/NOTES.md, "Large disk images").
# usage: tb/de25/oric_edsk.py [IMAGE...]
import glob, os, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
def scan(d, a5):
    wide = len(d) >> 19 & 1 and not a5        # upstream reads the buffer with 10 address bits from 512 KB on
    entries, abits = (4096, 12) if a5 else (1992, 11)
    buf, tsizes = bytearray(2048), [0] * 256
    table, size, sectors, track, side, lo = {}, 0, 0, 0, 0, 0
    if d[:16] != b'EXTENDED CPC DSK': return None
    for a in range(len(d)):
        if a % 512 == 0: buf[0:len(d[a:a+512])] = d[a:a+512]      # every block goes to the buffer's first 512 bytes
        v = buf[a % (1024 if wide else 512)]
        if a == 52: tsize, pos, tpos = v << 8, 0, 1
        elif 52 < a < 218: tsizes[a - 52] = v
        if a >= 256 and tsize:
            if pos == 16: track = v & 127
            elif pos == 17: side = v & 1
            elif pos == 21: sectors = v
            elif pos >= 24 and sectors:
                if pos % 8 == 2: sec = v
                if pos % 8 == 6: lo = v
                if pos % 8 == 7:
                    if v << 8 | lo:
                        if size < entries: table[size] = (track, side, sec)
                        size = size + 1 & (1 << abits) - 1
                    sectors -= 1
            pos += 1
            if pos >= tsize: tsize, pos, tpos = tsizes[tpos & 255] << 8, 0, tpos + 1
    found = set(list(table.values())[:size])
    return [sum(1 for t, h, s in found if h == k) for k in (0, 1)]
def truth(d):
    n, a = [0, 0], 256
    for k in range(d[48] * d[49]):
        if d[52 + k]: n[d[a + 17] & 1] += d[a + 21]
        a += d[52 + k] << 8
    return n
bad = 0
for f in sys.argv[1:] or sorted(glob.glob('dsk/*')):
    d = open(f, 'rb').read(); u = scan(d, False)
    if u is None: print('     %s: not an extended image' % f); continue
    w, a5 = truth(d), scan(d, True); bad |= a5 != w
    print('%s %s, %d bytes: sectors on side 0 and 1: %s; upstream finds %s, this board %s' % ('ok  ' if a5 == w else 'FAIL', f, len(d), w, u, a5))
print('FAILED: oric_edsk' if bad else 'PASSED: oric_edsk')
sys.exit(bad)
