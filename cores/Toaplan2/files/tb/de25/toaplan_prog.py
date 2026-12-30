#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Made-up programs for the whole-emu bench (toaplan_emu_tb.sv); no game's data. usage: toaplan_prog.py OUTDIR
# The 68000 fills the video chip, the palette and the text RAM with random words, starts the sound CPU, then sums the ROM and
# moves data for ever; its interrupt moves the layers and the sprites, plays a note and acknowledges. Sound CPU: V25 or Z80.
import os
import sys

IMAGE = 0x20000          # the bench's copies of the loaders take this length instead of the 4 to 9 MB of a game


class M68:
    def __init__(self, org):
        self.org, self.w, self.lab, self.fix = org, [], {}, []

    def pc(self):
        return self.org + 2 * len(self.w)

    def e(self, *ws):
        self.w += [x & 0xFFFF for x in ws]

    def l(self, name):
        self.lab[name] = self.pc()

    def rel(self, op, name):
        self.e(op)
        self.fix.append((len(self.w), name))
        self.e(0)

    def lea(self, n, a): self.e(0x41F9 | n << 9, a >> 16, a)
    def movi(self, v, a): self.e(0x33FC, v, a >> 16, a)
    def movib(self, v, a): self.e(0x13FC, v & 255, a >> 16, a)
    def imm(self, n, v): self.e(0x303C | n << 9, v)
    def st(self, n, a): self.e(0x33C0 | n, a >> 16, a)
    def ld(self, n, a): self.e(0x3039 | n << 9, a >> 16, a)
    def lcg(self): self.e(0xE658, 0x0640, 13849)                  # D0 = (D0 rotated right by 3) + 13849
    def bra(self, n): self.rel(0x6000, n)
    def bsr(self, n): self.rel(0x6100, n)
    def dbra(self, d, n): self.rel(0x51C8 | d, n)
    def rts(self): self.e(0x4E75)

    def out(self):
        for at, n in self.fix:
            self.w[at] = (self.lab[n] - (self.org + 2 * at)) & 0xFFFF
        return b''.join(x.to_bytes(2, 'big') for x in self.w)


def v25():
    b = bytearray()
    e = lambda *x: b.extend(x)
    wait = lambda: e(0xA0, 1, 0, 0xA8, 0x80, 0x75, 0xF9)                    # until the YM2151 is free
    def wr(r, v):
        wait(); e(0xB0, r, 0xA2, 0, 0, 0xB0, v, 0xA2, 1, 0)
    e(0x31, 0xC0, 0x8E, 0xD8, 0xB8, 0x00, 0xF8, 0x8E, 0xC0)
    for r, v in FM: wr(r, v)
    top = len(b)
    e(0x26, 0xFE, 0x06, 0x00, 0x10)                                         # a counter the 68000 reads
    wait(); e(0xB0, 0x28, 0xA2, 0, 0, 0x26, 0xA0, 0x10, 0x10, 0xA2, 1, 0)   # the note the 68000 sent
    e(0xB0, 0x81, 0xA2, 4, 0, 0xB0, 0x10, 0xA2, 4, 0, 0xA0, 4, 0, 0x26, 0xA2, 0x01, 0x10)
    e(0xB9, 0x80, 0x01, 0xE2, 0xFE)
    e(0xE9, (top - len(b) - 3) & 255, (top - len(b) - 3) >> 8 & 255)
    return bytes(b)


def z80():
    b = bytearray()
    e = lambda *x: b.extend(x)
    def wr(r, v):
        e(0x3E, r, 0x32, 0, 0xE0, 0x06, 8, 0x10, 0xFE, 0x3E, v, 0x32, 1, 0xE0, 0x06, 24, 0x10, 0xFE)
    e(0x31, 0xF0, 0x87)
    for r, v in ((1, 0x20), (0x20, 0x21), (0x23, 0x21), (0x40, 0x10), (0x43, 0), (0x60, 0xF4), (0x63, 0xF4), (0x80, 0x24), (0x83, 0x24),
                 (0xC0, 0x06), (0xB0, 0x2D)): wr(r, v)
    top = len(b)
    e(0x21, 0, 0x80, 0x34, 0x3A, 0x10, 0x80, 0x4F, 0x3E, 0xA0, 0x32, 0, 0xE0, 0x06, 8, 0x10, 0xFE, 0x79, 0x32, 1, 0xE0)
    e(0x3A, 0, 0xE0, 0x32, 1, 0x80, 0x06, 0, 0x10, 0xFE, 0xC3, top & 255, top >> 8)
    return bytes(b)


FM = [(0x20, 0xC7), (0x28, 0x4A), (0x30, 0)] + [(0x40 + 8 * i, 1 + i) for i in range(4)] + [(0x60 + 8 * i, 8) for i in range(4)] + \
     [(0x80 + 8 * i, 0x1F) for i in range(4)] + [(0xA0 + 8 * i, 0) for i in range(4)] + [(0xC0 + 8 * i, 0) for i in range(4)] + \
     [(0xE0 + 8 * i, 0x0F) for i in range(4)] + [(0x08, 0x78)]
BOARDS = {   # work RAM, its last 16-bit word, palette, GP9001s, text RAMs, inputs, shared RAM, sound
    'v25': dict(work=0x100000, pal=0x400000, gps=(0x300000, 0x500000), text=(), io=0x200000, sh=0x210000, snd='v25'),
    't24': dict(work=0x100000, pal=0x300000, gps=(0x200000,), text=((0x400000, 0x1000), (0x500000, 0x1000)), io=0x700006, sh=0, snd='68k'),
    't25': dict(work=0x080000, pal=0x0C0000, gps=(0x140000,), text=(), io=0x19C02C, sh=0x190000, snd='z80'),
}


def program(b):
    p = M68(0x400)
    W = b['work']
    p.e(0x46FC, 0x2700)
    p.imm(0, 0x1234)
    p.lea(0, b['pal']); p.imm(2, 1023); p.l('pal'); p.lcg(); p.e(0x30C0); p.dbra(2, 'pal')
    p.lea(0, W); p.imm(2, 0x3FF); p.l('wk'); p.lcg(); p.e(0x30C0); p.dbra(2, 'wk')
    for i, (a, n) in enumerate(b['text']):
        p.lea(0, a); p.imm(2, n // 2 - 1); p.l('tx%d' % i); p.lcg(); p.e(0x30C0); p.dbra(2, 'tx%d' % i)
    for i, g in enumerate(b['gps']):
        p.movi(0, g); p.lea(1, g + 4); p.imm(2, 0x1BFF); p.l('vr%d' % i); p.lcg(); p.e(0x3280); p.dbra(2, 'vr%d' % i)
        for r in range(8): p.movi(r, g + 8); p.movi(0x40 * r, g + 12)
    for i, v in enumerate((0x5A11, 0x2233, 0x4455, 0x66A5)): p.movi(v, W + 0x40 + 2 * i)     # the score table
    p.movi(0, W + 0x100)
    if b['snd'] == 'v25':
        p.lea(0, 0x3000); p.lea(1, b['sh'] + 1); p.imm(2, 0x3FF); p.l("cp"); p.e(0x1298, 0x5489); p.dbra(2, 'cp')
        for i, v in enumerate((0xEA, 0, 0, 0, 0xF8)): p.movib(v, b['sh'] + 2 * (0x7FF0 + i) + 1)
        p.movi(0x20, 0x20001C)
    if b['snd'] == '68k':
        for r, v in FM: p.imm(3, r); p.imm(4, v); p.bsr('ym')
    p.e(0x46FC, 0x2000)
    p.lea(2, 0x10000); p.imm(1, 0)
    p.l('main')
    p.e(0x204A); p.imm(2, 63); p.l('sum'); p.e(0xD258, 0xB141, 0x3018); p.dbra(2, 'sum')      # add, eor, and random words of ROM
    p.st(1, W + 0x200); p.ld(5, W + 0x200)
    p.lcg(); p.st(0, b['pal'] + 0x7F0)
    p.ld(5, b['gps'][0] + 12); p.st(5, W + 0x202)
    p.ld(5, b['io']); p.st(5, W + 0x204)
    p.e(0x5279, (W + 0x110) >> 16, W + 0x110)
    if b['sh']: p.ld(5, b['sh'] + (0x2000 if b['snd'] == 'v25' else 0)); p.st(5, W + 0x206)
    p.e(0xD5FC, 0, 0x0306); p.e(0x240A, 0x0282, 7, 0xFFFE, 0x2442)                            # a2 += 0x306, kept inside 512 KB
    p.bra('main')
    p.l('ym')                                                                                # D3 register, D4 value
    p.st(3, 0x700014); p.e(0x4E71, 0x4E71, 0x4E71, 0x4E71)
    p.st(4, 0x700016); p.imm(5, 60); p.l('ymw'); p.dbra(5, 'ymw'); p.rts()
    p.l('irq')
    p.e(0x48E7, 0xFFFE)
    p.e(0x5279, (W + 0x100) >> 16, W + 0x100); p.ld(6, W + 0x100)
    for g in b['gps']:
        for r in range(8): p.movi(r, g + 8); p.st(6, g + 12)
        p.movi(0x1800, g); p.lea(1, g + 4); p.e(0x3006); p.imm(2, 63); p.l('sp%x' % g); p.lcg(); p.e(0x3280); p.dbra(2, 'sp%x' % g)
    if b['snd'] == 'v25': p.st(6, b['sh'] + 0x2020)
    if b['snd'] == 'z80': p.st(6, b['sh'] + 0x20)
    if b['snd'] == '68k':
        p.imm(3, 0x28); p.e(0x3806); p.bsr('ym')
        p.movi(0x81, 0x700010); p.imm(5, 60); p.l('ok'); p.dbra(5, 'ok'); p.movi(0x10, 0x700010)
    p.movi(15, b['gps'][0] + 8); p.movi(0, b['gps'][0] + 12)
    p.e(0x4CDF, 0x7FFF, 0x4E73)
    p.lab['stack'] = W + 0x3F00
    return p


def image(b, name):
    p = program(b)
    code = p.out()
    x, rom = 0x2545F491, bytearray()
    while len(rom) < IMAGE:
        x ^= x << 13 & 0xFFFFFFFF; x ^= x >> 17; x ^= x << 5 & 0xFFFFFFFF
        rom += x.to_bytes(4, 'little')
    vec = [p.lab['stack'], 0x400] + [p.lab['irq']] * 62
    rom[0:256] = b''.join(v.to_bytes(4, 'big') for v in vec)
    rom[0x400:0x400 + len(code)] = code
    assert 0x400 + len(code) < 0x3000
    if b['snd'] == 'v25':
        c = v25(); assert len(c) < 0x400
        rom[0x3000:0x3000 + len(c)] = c
    if b['snd'] == 'v25':        # ToaplanV25 takes its games' dumps, whose bytes are swapped; Toaplan2 swaps in t2_prog_fetch.sv
        rom[0::2], rom[1::2] = rom[1::2], rom[0::2]
    open(os.path.join(sys.argv[1], name + '.bin'), 'wb').write(rom)
    if b['snd'] == 'z80':
        z = z80()
        open(os.path.join(sys.argv[1], name + '.snd'), 'wb').write(z + bytes(32768 - len(z)))


for n, b in BOARDS.items():
    image(b, n)
