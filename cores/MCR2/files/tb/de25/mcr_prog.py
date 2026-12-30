#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Made-up ROM set for the whole-core bench: two Z80 programs and noise for the graphics. usage: mcr_prog.py OUTDIR
Writes rom.hex (the download image of index 0) and bg.hex (index 2), one byte a line."""
import random
import sys


class Z80:
    def __init__(self, org=0):
        self.b, self.org, self.labels, self.fix = bytearray(), org, {}, []

    def pc(self):
        return self.org + len(self.b)

    def e(self, *x):
        self.b.extend(v & 0xFF for v in x)

    def w(self, v):
        if isinstance(v, str):
            self.fix.append((len(self.b), v))
            v = 0
        self.e(v, v >> 8)

    def label(self, n):
        self.labels[n] = self.pc()

    def done(self):
        for at, n in self.fix:
            self.b[at:at + 2] = self.labels[n].to_bytes(2, 'little')
        return self.b

    def ld_a(self, n): self.e(0x3E, n)
    def out(self, p): self.e(0xD3, p)
    def in_(self, p): self.e(0xDB, p)
    def sta(self, a): self.e(0x32); self.w(a)
    def lda(self, a): self.e(0x3A); self.w(a)
    def ld_hl(self, n): self.e(0x21); self.w(n)
    def ld_bc(self, n): self.e(0x01); self.w(n)
    def ld_sp(self, n): self.e(0x31); self.w(n)
    def jp(self, a): self.e(0xC3); self.w(a)
    def call(self, a): self.e(0xCD); self.w(a)

    def fill(self, at, n, mul, add):
        """n bytes from `at`: low byte of the address times mul plus add."""
        self.ld_hl(at)
        self.ld_bc(n)
        top = self.pc()
        self.e(0x7D)                 # ld a,l
        self.e(0x4F) if False else None
        for _ in range(mul - 1):
            self.e(0x85)             # add a,l
        self.e(0xC6, add)            # add a,add
        self.e(0x77, 0x23, 0x0B)     # ld (hl),a; inc hl; dec bc
        self.e(0x78, 0xB1)           # ld a,b; or c
        self.e(0xC2)
        self.w(top)


def main_cpu():
    c = Z80()
    c.e(0xF3)                        # di
    c.ld_sp(0xC7F0)
    c.ld_a(0x02); c.e(0xED, 0x47)    # ld i,a
    c.e(0xED, 0x5E)                  # im 2
    c.ld_a(0x00); c.out(0xF0)        # the CTC's vector
    c.ld_a(0xD5); c.out(0xF3); c.ld_a(0x01); c.out(0xF3)     # channel 3: each trigger (line 493)
    c.ld_a(0x85); c.out(0xF0); c.ld_a(0x40); c.out(0xF0)     # channel 0: a timer
    c.fill(0xFF80, 127, 3, 0x11)     # palette, up to the last byte but one
    c.fill(0xE800, 2048, 1, 0x00)    # tiles
    c.fill(0xE000, 512, 3, 0x40)     # sprites
    c.e(0xFB)                        # ei
    c.label('loop')
    for p, a in enumerate((0, 1, 2, 3, 4, 7)):
        c.in_(a); c.sta(0xC010 + p)
    c.lda(0xC000); c.e(0x3C); c.sta(0xC000)                  # a counter
    c.out(0x1C); c.lda(0xC010); c.out(0x1D); c.lda(0xC011); c.out(0x1E); c.lda(0xC000); c.e(0xE6, 0x3F); c.out(0x1F)
    c.out(0x04)
    c.lda(0xC020); c.sta(0xC030)                             # what a save restored
    c.lda(0xC400); c.sta(0xC401)
    c.lda(0xC000); c.ld_hl(0xC100); c.e(0x85, 0x6F, 0x77)    # hl+=a; ld (hl),a
    c.e(0x7E); c.sta(0xE842)                                 # read back to the screen
    c.lda(0xC001); c.sta(0xE910)
    c.lda(0xC000); c.sta(0xE004); c.sta(0xE00A)              # a sprite moves
    c.lda(0xE004); c.sta(0xC040); c.lda(0xE842); c.sta(0xC041)
    c.lda(0xC000); c.e(0xE6, 0x0F); c.sta(0xFF82); c.sta(0xFF93)
    c.ld_bc(0x0200)
    c.label('wait')
    c.e(0x0B, 0x78, 0xB1, 0xC2); c.w('wait')
    c.jp('loop')
    for n, cell in (('isr0', 0xC002), ('isr1', 0xC003), ('isr2', 0xC004), ('isr3', 0xC001)):
        c.label(n)
        c.e(0xF5, 0xE5)              # push af; push hl
        c.ld_hl(cell); c.e(0x34)     # inc (hl)
        if n == 'isr0':
            c.ld_a(0x01); c.out(0xF0); c.ld_a(0x85); c.out(0xF0); c.ld_a(0x80); c.out(0xF0)
        c.e(0xE1, 0xF1, 0xFB, 0xED, 0x4D)                    # pop; ei; reti
    b = c.b
    b.extend(b'\x00' * (0x200 - len(b)))
    for n in ('isr0', 'isr1', 'isr2', 'isr3'):
        b.extend(c.labels[n].to_bytes(2, 'little'))
    assert len(b) < 0xC000
    return c.done()


def sound_cpu():
    c = Z80()
    c.e(0xF3)
    c.ld_sp(0x83F0)
    c.jp('start')
    c.b.extend(b'\x00' * (0x38 - len(c.b)))
    c.e(0xF5, 0x3A); c.w(0xE000)                             # push af; read E000 clears the interrupt
    c.lda(0x8200); c.e(0x3C); c.sta(0x8200)
    c.e(0xF1, 0xFB, 0xC9)
    c.label('start')
    c.e(0xED, 0x56)                  # im 1

    def reg(chip, r, v):
        c.ld_a(r); c.sta(chip); c.ld_a(v); c.sta(chip + 2)
    for chip in (0xA000, 0xB000):
        reg(chip, 7, 0xF8)           # tones on, the ports out
        for r, v in ((0, 0x40), (1, 0), (2, 0x63), (3, 0), (4, 0x91), (5, 0), (8, 0x0F), (9, 0x0C), (10, 0x09), (14, 0x21), (15, 0x03)):
            reg(chip, r, v)
    c.e(0xFB)
    c.label('loop')
    for i, chip, r in ((0, 0xA000, 0), (1, 0xA000, 2), (2, 0xB000, 4), (3, 0xB000, 14)):
        c.lda(0x9000 + i); c.sta(0x8100 + i)                 # a command from the main CPU
        c.e(0x47)                    # ld b,a
        c.ld_a(r); c.sta(chip); c.e(0x78); c.sta(chip + 2)
        c.lda(chip + 1); c.sta(0x8110 + i)                   # the register read back
    c.lda(0x8200); c.sta(0xC000)     # status to the main CPU
    c.jp('loop')
    return c.done()


rom = bytearray(random.Random(1).randbytes(0x1C000))
m, s = main_cpu(), sound_cpu()
rom[0:0xC000] = m + b'\xFF' * (0xC000 - len(m))
rom[0xC000:0x10000] = s + b'\xFF' * (0x4000 - len(s))
bg = random.Random(2).randbytes(0x8000)                      # the first 16 lines of a background picture
for name, data in (('rom', rom), ('bg', bg)):
    with open('%s/%s.hex' % (sys.argv[1], name), 'w') as f:
        f.write(''.join('%02x\n' % v for v in data))
print('mcr_prog: main %d bytes, sound %d bytes, %d in all' % (len(m), len(s), len(rom)))
