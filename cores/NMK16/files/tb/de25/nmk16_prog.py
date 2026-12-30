# SPDX-License-Identifier: GPL-3.0-or-later
"""Programs for the emu bench (nmk16_emu_tb.sv): a 68000 program (tiles, palette, scroll, sprites, sound latch, both kinds of interrupt, a sum
of its own ROM in a loop), a Z80 program for the two families that have one (FM or YM2203, both OKIs, latch); the TLCS-90s run random bytes.
usage: nmk16_prog.py OUTDIR FAMILY   (afega gunnail macross2 raphero)"""
import random, sys
out, fam = sys.argv[1], sys.argv[2]
random.seed(1991)
SIZE = 0x6000
io, pal, scr, bg, tx, ram = {'afega': (0x080000, 0x088000, 0x084000, 0x090000, 0x09C000, 0x0C0000), 'gunnail': (0x080000, 0x088000, 0x08C000, 0x090000, 0x09C000, 0x0F0000)}.get(
    fam, (0x100000, 0x120000, 0x130000, 0x140000, 0x170000, 0x1F0000))
rom = bytearray(random.randrange(256) for _ in range(SIZE))
def w16(a, *v):
    for x in v: rom[a], rom[a + 1] = x >> 8 & 255, x & 255; a += 2
    return a
def w32(a, v): return w16(a, v >> 16, v & 0xFFFF)
H = lambda a: [a >> 16, a & 0xFFFF]
for v in range(256): w32(4 * v, 0x3F0)
w16(0x3F0, 0x4E73)
w32(0, ram + 0x7F00); w32(4, 0x400)
for l in range(1, 7): w32(4 * (24 + l), 0x300 + 0x20 * l)
w16(0x320, 0x5279, *H(ram + 0x102), 0x4E73)                                                   # level 1: a count
w16(0x340, 0x5279, *H(ram + 0x104), 0x33F9, *H(ram + 0x104), *H(scr + 4), 0x4E73)             # level 2: a scroll in mid-picture
w16(0x380, 0x5279, *H(ram + 0x100), 0x33F9, *H(ram + 0x100), *H(scr), 0x33F9, *H(ram + 0x100), *H(io + 0x1E),   # level 4: scroll, sound latch,
    0x33F9, *H(io), *H(ram + 0x120), 0x33F9, *H(io + 2), *H(ram + 0x122), 0x5279, *H(ram + 0x8006), 0x4E73)     # the pads, a sprite moves
p = []
def lea(r, a): p.extend([0x41F9 | r << 9, *H(a)])
def fill(a, n, add): lea(0, a); p.extend([0x323C, n - 1, 0x30C0, 0x0640, add, 0x51C9, 0xFFF8])
def wr(a, v): p.extend([0x33FC, v, *H(a)])
p.extend([0x303C, 0x1234])
fill(ram, 0x100, 0); p.extend([0x303C, 0]); fill(ram + 0x100, 0x20, 0)
p.extend([0x303C, 0x0123]); fill(pal, 0x400, 0x1357)
fill(bg, 0x2000, 0x0B35); fill(tx, 0x400, 0x2A6D)
if fam != 'afega': p.extend([0x303C, 0]); fill(scr, 0x200, 1)
for i in range(4): wr(scr + 2 * i, 3 * i)
if fam != 'afega': wr(io + 0x14, 0); wr(io + 0x18, 0); wr(io + 0x16, 0 if fam == 'gunnail' else 1)
TAB = 0x3000
for i in range(256):                                                                          # sprite words: visible, w/h, -, code, x, -, y, colour
    w16(TAB + 16 * i, 1 if i < 180 else 0, random.randrange(256) & 0x33, 0, random.randrange(0x2000), i * 37 % 384, 0, i * 29 % 240, i & 15)
lea(0, TAB); lea(1, ram + 0x8000); p.extend([0x323C, 0x7FF, 0x32D8, 0x51C9, 0xFFFC])          # MOVE.W (A0)+,(A1)+
def total(): lea(2, 0x1000); p.extend([0x7400, 0x323C, 0x03FF, 0xD49A, 0x51C9, 0xFFFC])       # D2 = the sum of 1024 longs of ROM
total(); p.extend([0x23C2, *H(ram + 0x110)])
p.extend([0x7E00, 0x46FC, 0x2000])
top = len(p)
p.extend([0x5247, 0x33C7, *H(ram + 0x118)])                                                  # ADDQ.W #1,D7; kept
total(); p.extend([0xB4B9, *H(ram + 0x110), 0x6706, 0x5279, *H(ram + 0x114)])                 # another sum: count an error
p.extend([0x2602, 0xC6C7, 0x86FC, 0x0123, 0x23C3, *H(ram + 0x130)])                           # MULU D7,D3; DIVU #$123,D3
p.extend([0x3007, 0x0240, 0x0FFE, 0x41F9, *H(bg), 0x3180, 0x0000, 0x3830, 0x0000, 0xB840, 0x6706, 0x5279, *H(ram + 0x114)])  # a tile written, read back
p.extend([0x3180, 0x0000])
p.extend([0x6000, ((top - len(p) - 1) * 2) & 0xFFFF])
assert 0x400 + 2 * len(p) < 0x1000
w16(0x400, *p)
open(out + '/rom.hex', 'w').write(''.join('%02x\n' % rom[i ^ 1] for i in range(SIZE)))        # the .mra's order: a word's low byte first

s = bytearray(random.randrange(256) for _ in range(0x20000))
if fam in ('afega', 'macross2'):
    m = fam == 'macross2'
    for i in range(0x8000): s[i] = 0
    def put(a, *b):
        for x in b: s[a] = x & 255; a += 1
        return a
    if m: L = [(7, 0x38), (8, 15), (9, 13), (10, 11), (0, 0x55), (1, 1), (2, 0x99), (3, 0), (4, 0x31), (5, 0), (6, 9), (0x27, 0x15), (0x24, 0xC0), (0x25, 0)] + [(r + o + c, v) for c in range(3) for o in (0, 4, 8, 12)
        for r, v in ((0x30, 1 + o // 4), (0x40, 0x10), (0x50, 0x1F), (0x60, 4), (0x70, 2), (0x80, 0x26))] + [(0xB0, 7), (0xB1, 7), (0xB2, 4), (0xA4, 0x22), (0xA0, 0x69), (0xA5, 0x1A), (0xA1, 0x11), (0xA6, 0x24), (0xA2, 0x80), (0x28, 0xF0), (0x28, 0xF1), (0x28, 0xF2)]
    else: L = [(0x14, 0x30), (0x10, 0xC0), (0x11, 0), (0x18, 0xC0), (0x19, 0x7F), (0x19, 0x90), (0x1B, 2)] + [(r + c, v) for c in range(8) for r, v in ((0x20, 0xC7), (0x28, 0x3A + 5 * c), (0x30, 0), (0x38, 0x21))] + [
        (r + c + o, v) for c in range(8) for o in (0, 8, 16, 24) for r, v in ((0x40, 1 + o // 8), (0x60, 0x18), (0x80, 0x1F), (0xA0, 5), (0xC0, 2), (0xE0, 0x26))] + [(8, 0x78 + c) for c in range(8)] + [(0x14, 0x15)]
    a = 0x200
    for q in L: a = put(a, *q)
    end = 0xFF if m else 2                                                                    # a register that the chip has not
    put(a, end)
    ya, yd = ([0xD3, 0], [0xD3, 1]) if m else ([0x32, 0x08, 0xF8], [0x32, 0x09, 0xF8])
    oki = (lambda v: [0x3E, v, 0xD3, 0x80, 0x3E, v, 0xD3, 0x88]) if m else (lambda v: [0x3E, v, 0x32, 0x0A, 0xF8])
    latch = [0x3A, 0x00, 0xF0 if m else 0xF8]
    v = 0xC0 if m else 0xF0                                                                    # the work RAM's page
    wait = [0x06, 0x08, 0x10, 0xFE]                                                            # LD B,8; DJNZ: the YM is busy
    a = put(0, 0x18, 0x7E)
    a = put(0x80, 0xF3, 0x31, 0xF0, v + (0x0F if m else 7), 0xED, 0x56, 0x21, 0x00, 0x02)
    lp = a; a = put(a, 0x7E, 0xFE, end, 0x28, 0); j = a
    a = put(a, *ya, 0x23, *wait, 0x7E, *yd, 0x23, *wait); a = put(a, 0x18, lp - a - 2); s[j - 1] = a - j
    a = put(a, *oki(0x81), *oki(0x10), *oki(0x82), *oki(0x20), 0xFB, 0x21, 0x00, v + 1)
    lp = a; a = put(a, 0x7E, 0x85, 0x77, 0x2C, *latch, 0x32, 0x10, v, 0x18, 0); s[a - 1] = lp - a & 255
    a = put(0x38, 0xF5, 0x3E, 0x27 if m else 0x14, *ya, 0x00, 0x00, 0x00, 0x3E, 0x15, *yd)
    a = put(a, 0x3A, 0x11, v, 0x3C, 0x32, 0x11, v, 0xF1, 0xFB, 0xED, 0x4D)
    assert a <= 0x66
    put(0x66, 0xED, 0x45)
open(out + '/snd.hex', 'w').write(''.join('%02x\n' % b for b in s))
prom = [0] * 256                                                                              # nmk_irq: bit 7 rising with a level in 6:4, bit 0 the sprite DMA
for y, x in ((120, 0x90), (150, 0xA0), (180, 0x90), (232, 0x01), (236, 0xC0)): prom[y] = x
open(out + '/prom.hex', 'w').write(''.join('%02x\n' % b for b in prom))
