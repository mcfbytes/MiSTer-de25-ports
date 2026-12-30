#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up ROM set for irobot_emu.sh in the order of the released MRA (25c20 hex bytes, index 0): random bytes, a 6809 program,
mathbox microcode and display lists of our own. No game data.   usage: irobot_prog.py OUTFILE SEED
Each round the program works every RAM of the board through every window while the mathbox runs, copies a display list, clears, swaps
and draws, turns the ROM and RAM banks, reads both sticks and the switches, writes colours, letters, sound and the NVRAM. Both interrupts
count. What it reads goes into a sum that it writes back, so one wrong byte changes all that follows."""
import random
import sys

rnd = random.Random(int(sys.argv[2]))
rom = bytearray(rnd.getrandbits(8) for _ in range(0x25C20))
pc = 0x6000
V, IRQN, FIRQN, ROUND, SUM, STAT, BANK, PTR = 0x10, 0x12, 0x13, 0x14, 0x16, 0x17, 0x18, 0x1A


def o(code, *words):
    """hex bytes, then 16-bit operands"""
    global pc
    for b in bytes.fromhex(code) + b''.join(bytes((w >> 8, w & 255)) for w in words):
        rom[pc - 0x6000] = b
        pc += 1


def back(op, to):                # a short branch back
    o(op + '%02X' % ((to - pc - 2) & 255))


def rand():                      # V = 5 V + c, also in D
    o('FC', V), o('58495849'), o('F3', V), o('C3', 13849), o('FD', V)


def at(base, mask):              # X = base + (random & mask)
    rand(), o('84%02XC4%02X' % (mask >> 8, mask & 255)), o('C3', base), o('1F01')


def add():                       # the sum takes A in
    o('BB', SUM), o('49'), o('B7', SUM)


def fill(count, base):           # COUNT random bytes from ROM to X on; Y the source
    rand(), o('841F'), o('C3', 0xA000), o('1F02'), o('C6%02X' % count)
    k = pc
    o('A6A0'), o('B8', SUM), o('A780'), o('5A'), back('26', k)


def read(count):                 # COUNT bytes from X on into the sum
    o('C6%02X' % count)
    k = pc
    o('A680'), add(), o('5A'), back('26', k)


o('1A50'), o('10CE', 0x07F0), o('4F'), o('1F8B')
for a in range(0x10, 0x1C):
    o('B7', a)
o('CC', 0x1234 + int(sys.argv[2])), o('FD', V)
for page, n in ((0x1800, 0), (0x1C00, 0), (0x1D00, 0), (0x1E00, 0), (0x1F00, 0)):
    o('8E', page), fill(n, page)
o('8640'), o('B7', STAT), o('B7', 0x1140)
o('1CAF')                        # both interrupts on
loop = pc
o('B7', 0x1900)
# the bank RAMs, then the mathbox's RAM from this side
for b in (0x00, 0x20, 0x40):
    o('86%02X' % (b | 0x18)), o('B7', 0x1180), at(0x0800, 0x07BF), fill(16, 0), o('3088F0'), read(16)
at(0x2000, 0x1FBF), fill(48, 0), o('3088D0'), read(48)
# object ROM, each window
for w in (0x00, 0x02, 0x08, 0x0A, 0x0C):
    o('86%02X' % w), o('B7', 0x1180), at(0x2000, 0x1FBF), read(24)
# wait for the last picture, then the mathbox runs while this side reads and writes its RAM
k = pc
o('B7', 0x1900), o('B6', 0x1080), o('8540'), back('26', k)
o('8618'), o('B7', 0x1180)
o('B6', STAT), o('8A10'), o('B7', 0x1140)
for _ in range(4):
    at(0x2000, 0x1FBF), read(40), at(0x2000, 0x1FBF), fill(8, 0)
k = pc
o('B7', 0x1900), o('B6', 0x1080), o('8520'), back('27', k)
# the other communication bank, which holds what the mathbox wrote: read it, then a display list over it
o('B6', STAT), o('8880'), o('B7', STAT), o('B7', 0x1140)
o('8610'), o('B7', 0x1180), at(0x2000, 0x0FBF), read(48)
o('B6', ROUND), o('8403'), o('48'), o('5F'), o('C3', 0xC000), o('1F02'), o('8E', 0x2000)
k = pc
o('ECA1'), o('ED81'), o('8C', 0x2200), back('25', k)
o('B6', STAT), o('8802'), o('B7', STAT), o('8A05'), o('B7', 0x1140)    # swap, clear, draw
at(0x2000, 0x0FBF), read(48)
o('B6', STAT), o('B7', 0x1140)
# sticks, switches, inputs
o('B6', ROUND), o('8401'), o('8E', 0x1B00), o('A786')
o('C680')
k = pc
o('5A'), back('26', k)
for a in (0x1300, 0x1000, 0x1040, 0x10C0):
    o('B6', a), add()
# colours and letters
at(0x1800, 0x003F), fill(6, 0), at(0x1C00, 0x03BF), fill(24, 0), o('3088E8'), read(24)
o('B6', SUM), o('B7', 0x1C00), o('8E', 0x1C00), read(2)
# sound: random registers, but each chip out of reset; ALLPOT, RANDOM
at(0x1400, 0x001F), fill(8, 0), o('8603')
for a in (0x1427, 0x142F, 0x1437, 0x143F):
    o('B7', a)
for a in (0x1420, 0x1422, 0x142A, 0x1400):
    o('B6', a), add()
# ROM banks
o('B6', ROUND), o('8407'), o('48'), o('B7', 0x11C0), at(0x4000, 0x1FBF), read(48), at(0x6000, 0x7FBF), read(32)
# the NVRAM: read, change; a recall every fourth round
at(0x1200, 0x00EF), read(16), at(0x1200, 0x00EF), fill(3, 0)
o('B6', ROUND), o('8403'), o('2609'), o('8600'), o('B7', 0x1140), o('8640'), o('2004'), o('B6', STAT), o('12')
o('BA', STAT), o('B7', 0x1140)
# cocktail and the letters' colour map change sometimes
o('B6', STAT), o('8820'), o('B7', STAT), o('B6', ROUND), o('4C'), o('B7', ROUND)
o('7E', loop)
irq = pc
o('7C', IRQN), o('B6', 0x1080), o('BB', IRQN), o('B7', 0x1C01), o('B7', 0x1100), o('3B')
firq = pc
o('B7', 0x1A00), o('7C', FIRQN), o('3B')
if pc > 0xA000:
    sys.exit('irobot_prog: the program is too long')
for v in range(0xFFF0, 0x10000, 2):
    a = {0xFFF6: firq, 0xFFF8: irq, 0xFFFE: 0x6000}.get(v, 0x6000)
    rom[v - 0x6000], rom[v - 0x5FFF] = a >> 8, a & 255


def fix(p, low=None):            # a pixel as the lists hold it, the colour in the low bits
    v = (p + 128) << 7
    return v | (rnd.getrandbits(7) if low is None else low)


for n in range(4):               # four display lists of 256 words
    m, table, free = [0xFFFF] * 256, [], 12
    kinds = [0x4, 0xC, 0x8, 0x4, 0x4] if n else [0x8, 0xC, 0x4, 0x2, 0xC]
    for t in kinds:
        table.append(t << 12 | free)
        w, c = [], rnd.getrandbits(6)
        if t == 0x8:
            for _ in range(8):
                w += [fix(rnd.randrange(256)), fix(rnd.randrange(240), rnd.getrandbits(6))]
            w += [0xFFFF]
        elif t == 0xC:
            for _ in range(4):
                a, b = sorted((rnd.randrange(232), rnd.randrange(232)))
                w += [fix(b), fix(a, rnd.getrandbits(6)), rnd.randrange(-90, 90) & 0xFFFF, fix(rnd.randrange(60, 190))]
            w += [0xFFFF]
        elif t == 0x4:
            y0 = rnd.randrange(0, 90)
            y1, y2 = y0 + rnd.randrange(20, 60), y0 + rnd.randrange(61, 120)
            left = [rnd.randrange(-60, 0) & 0xFFFF, fix(y1), rnd.randrange(0, 40), fix(y2), 0xFFFF, 0xFFFF]
            right = [rnd.randrange(0, 90), fix(y1 + 5), rnd.randrange(-60, 0) & 0xFFFF, fix(y2 + 9)]
            w = [free + 4 + len(left), fix(rnd.randrange(60, 130)), fix(rnd.randrange(130, 190)), fix(y0, c)] + left + right
        m[free:free + len(w)] = w
        free += len(w)
    if free > 256:
        sys.exit('irobot_prog: display list %d is too long: %d' % (n, free))
    m[:len(table)] = table
    for i, w in enumerate(m):
        rom[0x6000 + n * 512 + 2 * i], rom[0x6001 + n * 512 + 2 * i] = w >> 8, w & 255

for w in range(1024):            # the microcode: nearly straight on, short jumps, calls of small subroutines from word 960 on
    p = [rnd.getrandbits(4) for _ in range(13)]
    jump, to = 0, 0
    if w >= 960:
        jump = 7 if w % 8 == 7 else 0
    elif w < 900 and rnd.random() < 0.12:
        jump, to = rnd.choice(((1, w + 2 + rnd.randrange(6)), (2, w + 3), (3, w + 2), (4, w + 4), (5, w + 2), (6, 960 + 8 * rnd.randrange(8))))
    p[10] = p[10] & 3 | (12 if w == 940 else rnd.choice((0, 4, 8)))
    p[9] = p[9] & 1 | jump << 1
    p[6], p[7], p[5] = to >> 6, to >> 2 & 15, p[5] & 3 | (to & 3) << 2
    for k in range(13):
        rom[0x22820 + 1024 * k + w] = rnd.getrandbits(4) << 4 | p[k]
open(sys.argv[1], 'wb').write(rom)
print('irobot_prog: seed %s, program to %04x' % (sys.argv[2], pc))
