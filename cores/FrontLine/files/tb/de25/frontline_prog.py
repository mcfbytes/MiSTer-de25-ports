#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A ROM set of our own for frontline_emu.sh, no game's: 1E000 bytes in the order of rtl/rom_loader.sv. Three programs that fill the
video RAMs and then read and write the board's registers and RAMs in a random order: the main Z80, the sound Z80, the 68705.
usage: frontline_prog.py OUT [SEED]"""
import random
import sys

out, seed = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1
R = random.Random(seed)
rb = lambda: R.randrange(256)


def w16(v):
    return [v & 255, v >> 8]


def ldir(src, dst, n):
    return [0x21] + w16(src) + [0x11] + w16(dst) + [0x01] + w16(n) + [0xED, 0xB0]


def put(a, v):
    return [0x3E, v, 0x32] + w16(a)


def get(a, to=None):
    return [0x3A] + w16(a) + (([0x32] + w16(to)) if to else [])


# ---- the main Z80: 0000-7FFF, and the same text again behind the bank switch, so a switch does not lead it astray
main = [rb() for _ in range(0x8000)]
boot = [0xF3, 0x31, 0xF0, 0x87, 0xED, 0x56]                    # DI, SP, IM 1
for i, a in enumerate((0x9000, 0x9800, 0xA000, 0xA800, 0xB000, 0xB800)):
    boot += ldir(0x7000 + 64 * i, a, 0x100)                    # 32 tiles a plane
for a in (0xC080, 0xC480, 0xC880, 0xCC80):
    boot += ldir(0x7800, a, 0x100)
boot += ldir(0x7C00, 0xD000, 0x60) + ldir(0x7D00, 0xD100, 0xA0) + ldir(0x7E00, 0xD200, 0x80) + ldir(0x7E80, 0xD800, 0x80)
boot += put(0xD600, 0xF0) + put(0xD300, 0x08) + put(0xD506, 0x10) + put(0xD507, 0x02) + put(0xD508, 0) + put(0xD50E, 0)
boot += [0xFB, 0xC3] + w16(0x0400)
for i in range(0x7800, 0x7C00):
    main[i] &= 0x1F
main[0x0000:3] = [0xC3] + w16(0x0100)
main[0x0100:0x0100 + len(boot)] = boot
isr = [0xF5, 0xE5, 0x21, 0x00, 0x80, 0x34]                     # PUSH AF, PUSH HL, counts frames in 8000
for i in range(4):
    isr += get(0xD400 + i, 0x8010 + i)
isr += put(0xD508, 0) + [0xE1, 0xF1, 0xFB, 0xC9]
main[0x38:0x38 + len(isr)] = isr


def op():
    k = R.random()
    if k < 0.10:
        return put(0xD500 + R.randrange(6), rb())              # scroll
    if k < 0.14:
        return put(0xD506 + R.randrange(2), rb())
    if k < 0.17:
        return put(0xD300 + rb(), rb())
    if k < 0.21:
        return put(0xD600 + rb(), rb() | (0xF0 if R.random() < 0.8 else 0))
    if k < 0.31:
        return put(0xD100 + rb(), rb())                        # sprites
    if k < 0.38:
        a = 0xD200 + 2 * R.randrange(64)
        return put(a, rb()) + put(a + 1, rb())
    if k < 0.43:
        return put(0xD000 + rb(), rb())
    if k < 0.50:
        return put(0x9000 + R.randrange(0x3000), rb())
    if k < 0.56:
        return put(0xC000 + R.randrange(0x1000), rb())
    if k < 0.60:
        return put(0x8100 + R.randrange(0x600), rb()) + get(0x8100 + R.randrange(0x600), 0x8100 + R.randrange(0x600))
    if k < 0.63:
        return put(0xD509, rb()) + put(0xD50A, rb() & 0x7F) + get(0xD404, 0x8020) + get(0xD404, 0x8021)
    if k < 0.66:
        return get(0xD404 + R.randrange(4), 0x8022)
    if k < 0.70:
        return put(0xD50B, rb())
    if k < 0.72:
        return put(0xD50C, rb())
    if k < 0.74:
        return put(0xD50E, rb())
    if k < 0.76:
        return put(0xD50F, R.choice([5, 7, 12, 15, 22, 29, rb()])) + get(0xD40B, 0x8023)
    if k < 0.78:
        return put(0xD508, 0) + put(0xD50D, 0)
    if k < 0.82:
        return put(0xD40E, R.randrange(16)) + put(0xD40F, rb()) + get(0xD40F, 0x8024)
    if k < 0.84:
        return get(0xD48B, 0x8025) + get(0xD48B, 0x8026)
    if k < 0.90:
        return get(0xD400 + R.randrange(16), 0x8030 + R.randrange(16))
    if k < 0.92:
        return put(0x8800, rb())
    if k < 0.95:
        return get(0x8800 + R.randrange(2), 0x8027)
    a = R.choice([0xC000 + R.randrange(0x1000), 0xD000 + rb(), 0xD100 + rb(), 0xE000 + R.randrange(0x1000), 0x6000 + R.randrange(0x1000), 0xD800 + rb()])
    return get(a, 0x8100 + R.randrange(0x600))


def stream(m, at, end, ops):
    n = at
    while True:
        o = ops()
        if n + len(o) + 3 > end:
            break
        m[n:n + len(o)] = o
        n += len(o)
    m[n:n + 3] = [0xC3] + w16(at)


stream(main, 0x0400, 0x7000, op)
assert len(main) == 0x8000

# ---- the sound Z80: 4000 bytes
snd = [rb() for _ in range(0x4000)]
s = [0xF3, 0x31, 0xF0, 0x43, 0xED, 0x56]
AY = (0x4800, 0x4802, 0x4804)
for a in AY:
    for r, v in ((7, 0xC0 | 0x38 if a != 0x4804 else 0xF8), (0, rb()), (1, 1), (2, rb()), (3, 0), (8, 15), (9, 12), (10, 16), (11, 40), (12, 0), (13, 14), (14, rb()), (15, 0)):
        s += put(a, r) + put(a + 1, v)
s += [0xFB, 0xC3] + w16(0x0200)
snd[0:3] = [0xC3] + w16(0x0100)
snd[0x100:0x100 + len(s)] = s
i38 = [0xF5, 0x3A, 0x00, 0x40, 0x3C, 0x32, 0x00, 0x40, 0xF1, 0xFB, 0xC9]
snd[0x38:0x38 + len(i38)] = i38
i66 = [0xF5] + get(0x5000, 0x4001) + get(0x5001, 0x4002) + put(0x5000, 0) + [0xF1, 0xED, 0x45]
snd[0x66:0x66 + len(i66)] = i66


def sop():
    k = R.random()
    if k < 0.55:
        a, r = R.choice(AY), R.randrange(16)
        v = rb()
        if r == 7:
            v |= 0xC0
        if a == 0x4804 and r == 15:
            v = R.choice([0, 0, 1])                            # its bit 0 holds the NMI back
        return put(a, r) + put(a + 1, v)
    if k < 0.65:
        return get(R.choice(AY) + 1, 0x4003)
    if k < 0.75:
        return get(0x5001, 0x4004) + get(0x5000, 0x4005)
    if k < 0.80:
        return put(0x5001, 0)
    if k < 0.84:
        return put(0x5000, 0)
    if k < 0.94:
        return put(0x4010 + R.randrange(0x300), rb()) + get(0x4010 + R.randrange(0x300), 0x4010 + R.randrange(0x300))
    return get(0x3000 + R.randrange(0x1000), 0x4006)


stream(snd, 0x0200, 0x3000, sop)

# ---- the 68705: takes the main CPU's bytes and answers, turns its interrupt gate, and copies through the bus it asks for
A, B, C, DA, DB = 0, 1, 2, 4, 5
code, lab, fix = [], {}, []


def e(*b):
    code.extend(b)


def br(op_, l, *mid):
    code.extend([op_, *mid, 0])
    fix.append((len(code) - 1, l))


def bset(n, d):
    e(0x10 + 2 * n, d)


def bclr(n, d):
    e(0x11 + 2 * n, d)


def lda(v):
    e(0xA6, v)


def sta(d):
    e(0xB7, d)


lda(0xFF); sta(B); sta(DB); lda(0); sta(DA); sta(0x10)
lab['loop'] = len(code)
br(0x01, 'dma', C)                                             # BRCLR 0: nothing from the main CPU
bclr(1, B); e(0xB6, A); bset(1, B); e(0xA8, 0xFF); sta(A); e(0x3F, DA); e(0x33, DA); bclr(2, B); bset(2, B); e(0x3F, DA)
lab['dma'] = len(code)
bclr(0, B); bset(0, B)                                         # ~68INTRQ, 2 edges: the gate goes round
bclr(0, B); bset(0, B)
bclr(3, B)                                                     # the bus
lab['wait'] = len(code)
br(0x04, 'wait', C)                                            # BRSET 2: not yet
e(0x33, DA); lda(0x80); sta(A); bclr(7, B); bset(7, B); e(0xB6, 0x10); sta(A); bclr(6, B); bset(6, B); e(0x3F, DA)
bclr(5, B); e(0xB6, A); bset(5, B); sta(0x11)                  # reads a byte of the main RAM
e(0x33, DA); e(0x4C); sta(A); bclr(4, B); bset(4, B)           # and writes it, one more, behind it
lda(0xC0); sta(A); bclr(7, B); bset(7, B); e(0x3F, DA); bclr(5, B); e(0xB6, A); bset(5, B); sta(0x12)   # a tile
bset(3, B); e(0x3C, 0x10)
e(0xAE, 0x20); lab['d'] = len(code); e(0x5A); br(0x26, 'd')
br(0x20, 'loop')
for at, l in fix:
    d = lab[l] - (at + 1)
    assert -128 <= d < 128
    code[at] = d & 255
mcu = [0x9D] * 0x800
mcu[0x80:0x80 + len(code)] = code
for v in (0x7F8, 0x7FA, 0x7FC, 0x7FE):
    mcu[v:v + 2] = [0x00, 0x80]                                # vectors, high byte first

img = main + main + [rb() for _ in range(0x8000)] + snd + [rb() for _ in range(0x100)] + [0] * 0x700 + mcu + [rb() for _ in range(0x1000)]
assert len(img) == 0x1E000, hex(len(img))
open(out, 'wb').write(bytes(img))
