#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/pcxtega_disk.sh's files. usage: pcxtega_disk.py rom|short|srst|srst16|many|race6..race12 BIN OUT.hex   the guest program with a table (srst: with software resets)
#   pcxtega_disk.py images DIR   hd.hex and fd.hex, no word twice; hd.want and fd.want, what the table leaves of them
#   pcxtega_disk.py image DIR NAME DUMP   compares a run's image with NAME.want
import struct, sys
HD, FD = 256, 720                       # sectors: the disk's part that is used, a 360 KB floppy
RD, WR, FR, FW, CMP, SRST, RR, RW, WRR, SRR, RRG, RWG = range(1, 13)
A, B = 0x1080, 0x1480                   # buffers: B is 16 KB behind A, where the program compares; both within one DMA page


def copy(src, dst, n): return [(RD, n, src, A), (WR, n, dst, A), (RD, n, dst, B), (CMP, n, 0, A)]


TABLE = copy(3, 100, 1) + [(FR, 1, 20, A), (FW, 1, 200, A), (FR, 1, 200, B), (CMP, 1, 0, A)] + copy(10, 110, 5) + \
    [(FR, 2, 300, A), (WR, 2, 120, A), (RD, 2, 120, B), (CMP, 2, 0, A)] + copy(30, 130, 16) + \
    [(RD, 3, 60, A), (FW, 3, 399, A), (FR, 3, 399, B), (CMP, 3, 0, A), (WR, 1, 150, A), (RD, 1, 150, B), (CMP, 1, 0, A)]
SHORT = TABLE[:12]
SR = []
for k, d in enumerate((1, 20, 60, 100, 140, 180, 240, 320, 420, 600)):
    SR += [(SRST, 4, d, A)] + copy(5 + k, 160 + k, 1 + k % 5)


MANY = copy(10, 110, 2) + copy(30, 130, 16) + copy(50, 150, 1) + [(FR, 2, 300, A), (FW, 2, 200, A), (FR, 2, 200, B), (CMP, 2, 0, A)]
RACE = {'race6': [(SRST, 4, 3000, A)] + copy(5, 160, 4),
        'race7': [(RR, 4, 20, A), (RD, 4, 28, B), (CMP, 4, 0, A)] + copy(5, 160, 4),
        'race8': [(RD, 4, 40, A), (RW, 4, 120, A), (RD, 4, 128, B), (CMP, 4, 0, A)] + copy(5, 160, 4),
        'race10': [(SRR, 4, 20, A), (RD, 4, 28, B), (CMP, 4, 0, A)] + copy(5, 160, 4),
        'race11': [(RRG, 4, 20, A), (RD, 4, 28, B), (CMP, 4, 0, A)] + copy(5, 160, 4),
        'race12': [(RD, 4, 40, A), (RWG, 4, 120, A), (RD, 4, 128, B), (CMP, 4, 0, A)] + copy(5, 160, 4),
        'race9': [(RD, 1, 40, A), (WRR, 1, 140, A), (RD, 1, 148, B), (CMP, 1, 0, A)] + copy(5, 160, 4)}
SR16 = [(op, 16, at, seg) if op == SRST else (op, n, at, seg) for op, n, at, seg in SR]
TABLES = dict(RACE, srst16=SR16, rom=TABLE, short=SHORT, srst=SR, many=MANY)


def word(seed, i): return (seed * 40503 ^ (i * 2654435761 >> 7) ^ i) & 0xFFFF
def image(seed, n): return [word(seed, i) for i in range(n * 256)]


def want(table):
    disk = {0: image(3, HD), 1: image(5, FD)}; buf = {}
    for op, n, at, seg in table:
        d = disk[op in (FR, FW)]
        if op in (RD, FR): buf[seg] = d[at * 256:(at + n) * 256]
        if op == WRR: d[at * 256:(at + n) * 256] = buf[seg][:n * 256]
        if op in (RR, WRR, SRR, RRG): buf[seg] = d[(at + 8) * 256:(at + 8 + n) * 256]
        if op in (RW, RWG): d[(at + 8) * 256:(at + 8 + n) * 256] = buf[seg][:n * 256]
        if op in (WR, FW): d[at * 256:(at + n) * 256] = buf[seg][:n * 256]
        if op == CMP: assert buf[A][:n * 256] == buf[B][:n * 256]
    return disk


def put(name, words): open(name, 'w').write(''.join('%04x\n' % w for w in words))


mode = sys.argv[1]
if mode in TABLES:
    code = open(sys.argv[2], 'rb').read()
    for op, n, at, seg in TABLES[mode]: code += struct.pack('<BBHH', op, n, at, seg)
    code += bytes(1); code += bytes(len(code) & 1)
    w = struct.unpack('<%dH' % (len(code) // 2), code)
    rom = [(2 * i, x) for i, x in enumerate(w)] + [(0xFFF0, 0x00EA), (0xFFF2, 0x0000), (0xFFF4, 0x00F0)]
    open(sys.argv[3], 'w').write(''.join('%04x %04x\n' % x for x in rom))
    print('program: %d bytes, %d operations' % (len(code), len(TABLES[mode])))
elif mode == 'images':
    put(sys.argv[2] + '/hd.hex', image(3, HD)); put(sys.argv[2] + '/fd.hex', image(5, FD))
    for t, s in [(TABLE, ''), (SHORT, '_short'), (SR, '_srst'), (MANY, '_many')] + [(t, '_' + n) for n, t in RACE.items()]:
        d = want(t); put(sys.argv[2] + '/hd%s.want' % s, d[0]); put(sys.argv[2] + '/fd%s.want' % s, d[1])
else:
    a = open('%s/%s.want' % (sys.argv[2], sys.argv[3])).read().split()
    b = [x for x in open(sys.argv[4]).read().split() if not x.startswith(('//', '@'))]
    bad = [i for i, (x, y) in enumerate(zip(a, b)) if x != y]
    if len(a) != len(b) or bad: sys.exit('FAIL %s: %d words, %d wrong, the first in sector %s' % (sys.argv[4], len(b), len(bad), bad and bad[0] // 256))
