#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/cv_lock.sh: a made-up 16 KB test program for the 6502 as $readmemh text. No vendor code is in it.
# It writes and reads the video RAM, the VDP's registers, the zero page, the cartridge area, the PIA and, through it, the sound chip.
import random
import sys
R = random.Random(int(sys.argv[1]))
m = []


def b(*x):
    m.extend(v & 255 for v in x)


def sta(a):
    b(0x8D, a, a >> 8)


def lda(a):
    b(0xAD, a, a >> 8)


def imm(v):
    b(0xA9, v)


def mix():
    b(0x45, 0x10)                               # EOR $10, the pass counter: no pass is like the last


def org():
    return 0xC000 + len(m)


def loop(n, body):
    b(0xA2, n)                                  # LDX #n
    t = org()
    body()
    b(0xCA, 0xD0, t - (org() + 3))              # DEX, BNE


def vreg(r, v):
    imm(v); sta(0x3001); imm(0x80 | r); sta(0x3001)


def vaddr(wr):
    imm(R.randrange(256)); mix(); sta(0x3001); imm(R.randrange(64) | (0x40 if wr else 0)); sta(0x3001)


def vwrite():
    vaddr(True)
    fast = R.random() < 0.3
    loop(R.randrange(4, 60), lambda: (b(0x8A), mix(), b(0x65, R.randrange(0x20, 0x80)), sta(0x3000), [b(0xEA) for _ in range(0 if fast else 6)]))


def vread():
    vaddr(False)
    loop(R.randrange(4, 60), lambda: (lda(0x2000), b(0x95, R.randrange(0x20, 0x80)), sta(0x1000), b(0xEA, 0xEA)))


def vmode():
    r = R.randrange(8)
    vreg(r, {0: R.choice([0, 2]), 1: R.choice([0xE0, 0xE2, 0xE1, 0xE3, 0xF0, 0xE8, 0xC0]), 2: R.randrange(16), 3: R.choice([0xFF, 0x7F, R.randrange(256)]),
             4: R.randrange(8), 5: R.randrange(128), 6: R.randrange(8), 7: R.randrange(256)}[r])


def pia():
    a = 0x1000 + R.randrange(4)
    if a & 1 and R.random() < 0.6:
        imm(R.choice([0x00, 0x04, 0x36, 0x3E, 0x24, 0x2C, 0x34, 0x3C]))
    else:
        imm(R.randrange(256)); mix()
    sta(a)
    lda(0x1000 + R.randrange(4)); b(0x85, R.randrange(0x20, 0x80))


def porta():                                    # drive some pins, then let some of them go: they keep their level
    for ddr in (R.randrange(256) | 0x18, R.randrange(256) & 0xE7):
        imm(0x30); sta(0x1001); imm(ddr); sta(0x1000); imm(0x34); sta(0x1001)
        imm(R.randrange(256)); mix(); sta(0x1000); lda(0x1000); b(0x85, R.randrange(0x20, 0x80))


def sound():                                    # direction, then data with CB2 as a pulse
    imm(0x32); sta(0x1003); imm(0xFF); sta(0x1002); imm(0x2E); sta(0x1003)
    for _ in range(R.randrange(1, 4)):
        imm(R.randrange(256)); mix(); sta(0x1002); lda(0x1002)


def ram():
    z = R.randrange(0x20, 0x80)
    b(0xE6, z, 0xA5, z, 0x48, 0x68)             # INC z, LDA z, PHA, PLA
    a = R.choice([0x0200, 0x0700, 0x0C00]) + R.randrange(200)
    sta(a); b(0xEE, a, a >> 8); lda(a); sta(0x1000)     # INC a: a read, two writes, a read


def cart():
    a = R.choice([0x4000, 0x6000, 0x8000, 0xA000]) + R.randrange(0x1F00)
    loop(R.randrange(2, 20), lambda: (b(0x9D, a, a >> 8), b(0xBD, a, a >> 8), b(0x65, 0x10), b(0x95, 0x20), sta(0x1000)))


def bcd():
    b(0xF8, 0x18, 0xA5, R.randrange(0x20, 0x80), 0x69, R.randrange(256), 0xD8); sta(0x1000)


b(0x78, 0xD8, 0xA2, 0xFF, 0x9A)                 # SEI, CLD, LDX #$FF, TXS
for r, v in enumerate([2, 0xE2, 6, 0xFF, 3, 0x36, 7, 0x4E]):
    vreg(r, v)
b(0x58)                                         # CLI
top = org()
b(0xE6, 0x10)
while len(m) < 0x3E00:
    R.choice([vwrite, vwrite, vread, vread, vmode, pia, pia, porta, sound, ram, ram, cart, bcd])()
b(0x4C, top, top >> 8)
irq = org()
b(0x48); lda(0x2001); b(0x85, 0x11, 0xE6, 0x12, 0x68, 0x40)
m += [0xEA] * (0x3FFA - len(m))
b(irq, irq >> 8, 0x00, 0xC0, irq, irq >> 8)
assert len(m) == 0x4000
print('\n'.join('%02x' % v for v in m))
