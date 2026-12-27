#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A random Z80 program of our own for trs80_lock.sh, 12 KB as hex bytes on stdout: it writes the screen and the memory, reads the keyboard
# and uses every port of the machine. It never leaves its own code; the interrupt at 0038 acknowledges the clock and the disk controller.
import random

R = random.Random(80)
A = lambda: (R.randrange(0x3C00, 0x3FF0) if R.random() < .6 else R.randrange(0x4000, 0x7E00) if R.random() < .5 else R.randrange(0x8000, 0xBFF0))
W = lambda x: [x & 255, x >> 8]
B = lambda: R.randrange(256)
OUTS = [0x00, 0x00, 0x00, 0x01, 0x04, 0x05, 0x08, 0x08, 0x08, 0xE8, 0xE9, 0xEA, 0xEB, 0xEB, 0xFD, 0xFE, 0xFF, 0xFF, 0x1E, 0x1F, 0x40]
INS = [0x00, 0x04, 0x08, 0x09, 0x09, 0xE8, 0xE9, 0xEA, 0xEB, 0xEB, 0xFD, 0xFF, 0xFF, 0x1E, 0x40]


def out(p):
    # the mapper takes any of its two bits: the program lies at 0000 and at C000. Tones need the channels open and a volume.
    if p == 0x1F:
        reg = R.choice([0, 1, 2, 3, 4, 5, 7, 8, 8, 9, 10])
        return [0x3E, reg, 0xD3, 0x1F, 0x3E, 0x38 if reg == 7 else 0x0F if reg > 7 else 0x20 if reg % 2 == 0 else 0, 0xD3, 0x1E]
    return [0x3E, B() | (4 if p == 0xEA else 0), 0xD3, p]


def simple():
    k = R.randrange(9)
    r = R.choice([0, 1, 2, 3, 7])                      # B C D E A
    s = R.choice([0, 1, 2, 3, 4, 5, 6, 7])
    return ([0x80 | R.randrange(8) << 3 | s] if k < 3 else [0x40 | r << 3 | s] if k == 3 else [0x06 | r << 3, B()] if k == 4 else
            [0x04 | r << 3 | R.randrange(2)] if k == 5 else [0xCB, R.randrange(256) & 0xF8 | r] if k == 6 else
            [R.choice([0x27, 0x2F, 0x37, 0x3F, 0x07, 0x0F, 0x17, 0x1F, 0x08, 0xEB])] if k == 7 else [0xED, R.choice([0x44, 0x67, 0x6F])])


def block():
    k = R.random()
    if k < .22: return out(R.choice(OUTS))
    if k < .36: return [0xDB, R.choice(INS), 0x32] + W(A())
    if k < .40: return [0x01, R.choice(INS), 0, 0xED, 0x40 | R.choice([2, 3, 7]) << 3, 0x21] + W(A()) + [0x77]
    if k < .46: return [0x3A] + W(0x3800 + (1 << R.randrange(8))) + [0x32] + W(A())
    if k < .50: return [0x3A] + W(R.choice([0x37E0, 0x37EC, 0x37ED, 0x37EE])) + [0x32] + W(A())
    if k < .53: return [0x3E, B(), 0x32] + W(R.choice([0x37E0, 0x37ED, 0x37EE]))
    if k < .58: return [0x21] + W(A()) + [0x11] + W(A()) + [0x01] + W(R.randrange(1, 9)) + [0xED, R.choice([0xB0, 0xB8])]
    if k < .62: return [R.choice([0xDD, 0xFD]), 0x21] + W(A()) + [0xDD, 0x21] + W(A()) + [0xDD, 0x70 | R.choice([0, 1, 2, 3, 7]), R.randrange(16), 0xDD, 0x86, R.randrange(16)]
    if k < .66: return [0xF5, 0xC5] + simple() + [0xD1, 0xF1]
    if k < .72:
        s = simple()
        return [R.choice([0x18, 0x20, 0x28, 0x30, 0x38]), len(s)] + s
    return [0x21] + W(A()) + [x for _ in range(R.randrange(1, 6)) for x in simple() if True] + [0x21] + W(A()) + [0x70 | R.choice([0, 1, 2, 3, 7])]


rom = [0xF3, 0xC3] + W(0x60) + [0] * 0x34
rom += [0xF5, 0x3A, 0xE0, 0x37, 0x3A, 0xEC, 0x37, 0xF1, 0xFB, 0xC9]
rom += [0] * (0x60 - len(rom)) + [0x31] + W(0xBFFE) + [0xED, 0x56, 0xFB]
start = len(rom)
while len(rom) < 0x2FE0: rom += block() + ([0xFB] if R.random() < .05 else [])
rom += [0xC3] + W(start)
rom += [0] * (0x3000 - len(rom))
print('\n'.join('%02x' % x for x in rom))
