#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for setadowntown_emu.sh: noise for the graphics and samples, a small 68000 program and a small 65C02 program of our
own. No game data.
usage: setadowntown_prog.py OUT CHIP GAME   GAME: 0 DownTown's board, 7 Caliber 50's, 8 Thundercade's (rtl/downtown/downtown_board_cfg.sv)
OUT is the image as an MRA would give it, CHIP the same bytes at their places in the SDRAM (rtl/memory/gfx_swizzle.sv, written again)"""
import random
import sys

G = int(sys.argv[3])
rnd = random.Random(70 + G)
# RAMs (base, bytes) read and written, the registers' places; ctl, shr: the 65C02's control and the RAM shared with it
CFG = {
    0: dict(wram=0xF00000, rams=[], pal=(0x700000, 0x400), l0v=0x900000, l0c=0x800000, spry=0xD00000, spr=0xE00000, x1=0x100000, dsw=0x600000,
            ack=[0x300000], ctl=0xA00000, shr=0xB00000, prot=0x200000, bank=0x400000),
    7: dict(wram=0xFF0000, rams=[(0x200000, 0x1000), (0x904000, 0x1000)], pal=(0x700000, 0x400), l0v=0x900000, l0c=0x800000, spry=0xD00000, spr=0xE00000,
            x1=0, dsw=0x600000, ack=[], ctl=0, shr=0, prot=0, bank=0),
    8: dict(wram=0xE00000, rams=[], pal=(0x380000, 0x400), l0v=0, l0c=0, spry=0x600000, spr=0xC00000, x1=0, dsw=0, ack=[0x200000], ctl=0x800000,
            shr=0xA00000, prot=0, bank=0),
}[G]
C50, TC = G == 7, G == 8
CFG['size'] = 0x680000
CFG['gfx'] = (0x100000, 0x200000)
img = bytearray(rnd.randbytes(CFG['size']))
gb, gs = CFG['gfx']
for t in range(gb, gb + gs, 1024):        # some empty shapes, as in a game
    img[t:t + 256] = bytes(256)
pc = 0
V = CFG['wram'] + 0x2000                  # the program's own words


def w(*vs):
    global pc
    for v in vs:
        img[pc:pc + 2] = (v & 0xFFFF).to_bytes(2, 'big')
        pc += 2


def l(v): w(v >> 16, v)
def op(o, v): w(o), l(v)
def mw(v, to): w(0x33FC, v), l(to)                    # move.w #v,to
def bra(o, to): w(o, to - pc - 2)


def fill(base, size):                                 # noise from d0 and d1, 16 bytes a time round
    op(0x41F9, base), op(0x263C, size // 16 - 1)
    top = pc
    w(0x20C0, 0xD280, 0x20C1, 0xD280, 0x20C1, 0xD280, 0x20C1)         # move.l d0,(a0)+; three times add.l d0,d1; move.l d1,(a0)+
    op(0x0680, 0x12573691), w(0xE398), w(0x5383), bra(0x6400, top)    # addi.l; rol.l #1,d0; subq.l #1,d3; bcc


def touch(base, size, reg_v):              # one word of a RAM read, added to d6 and written back changed; the place moves on
    op(0x2239, reg_v), op(0x0681, 0x1236 if size > 0x1236 else 0x36), op(0x0281, (size - 1) & ~1), op(0x23C1, reg_v)    # d1 = the place
    op(0x207C, base), w(0xD1C1)                       # movea.l #base,a0; adda.l d1,a0
    w(0x3410), w(0xDC42), w(0x5442), w(0x3082)        # move.w (a0),d2; add.w d2,d6; addq.w #2,d2; move.w d2,(a0)
    w(0xDC50)                                         # add.w (a0),d6


l(CFG['wram'] + 0x3FF0), l(0x1000)
for i in range(2, 64):
    l(0x300 + 0x40 * (i - 24) if 24 <= i < 32 else 0x700)
for lev in range(8):                                  # interrupts: counted for each level, the scrolls moved, the sprites' half turned over
    pc = 0x300 + 0x40 * lev
    op(0x52B9, V + 0x100 + 4 * lev)
    for a in CFG['ack']:
        mw(0, a)
    if C50:                                           # acknowledged by a read: level 2 at 300000, level 4 at 100000
        op(0x4A79, 0x300000 if lev == 2 else 0x100000)
    if CFG['l0c']:
        op(0x33F9, V + 0x100 + 4 * lev + 2), l(CFG['l0c'])
    if lev == 2 and not C50:
        w(0x0A79, 0x0040), l(V + 0x140)               # eori.w #$40
        op(0x33F9, V + 0x140), l(CFG['spry'] + 0x602)
    w(0x4E73)
    assert pc <= 0x340 + 0x40 * lev, hex(pc)
pc = 0x700
op(0x52B9, V + 0x120), w(0x4E73)                      # anything else: none may come
pc = 0x1000
w(0x46FC, 0x2700), op(0x203C, 0x3A7C5E11 + G)
fill(CFG['wram'], 0x1000)
for b, s in CFG['rams']:
    fill(b, 0x1000)
fill(*CFG['pal']), fill(CFG['spr'], 0x4000), fill(CFG['spry'], 0x600)
if CFG['l0v']:
    fill(CFG['l0v'], 0x4000)
    mw(0x35, CFG['l0c']), mw(0x11, CFG['l0c'] + 2), mw(0, CFG['l0c'] + 4)
if CFG['prot']:
    fill(CFG['prot'], 0x200)
if CFG['bank']:
    for i in range(4):
        mw(1 << i, CFG['bank'] + 2 * i)
if CFG['x1']:
    fill(CFG['x1'], 0x4000)
    for ch in range(16):                              # voices: even ones play samples, odd ones a wave with an envelope
        for r, v in ((1, 0x77), (2, 0x40 + 9 * ch), (3, 1), (4, 0x10 + ch), (5, 0x80), (0, 1 if ch % 2 == 0 else 3)):
            mw(v, CFG['x1'] + 16 * ch + 2 * r)
for i, v in enumerate((0x00, 0x20, 0, 0)):            # the sprites' control bytes
    mw(v, CFG['spry'] + 0x600 + 2 * i)
if CFG['shr']:
    fill(CFG['shr'], 0x1000)
    for i in range(8):
        mw(0, CFG['shr'] + 0xE00 + 2 * i)             # the 65C02's counters
    mw(0, CFG['ctl']), mw(1, CFG['ctl']), mw(0x5A, CFG['ctl'] + 4), mw(0xC3, CFG['ctl'] + 6)     # the 65C02 started again
if C50:
    mw(0, 0x500000), mw(0x10, 0x500000)
op(0x42B9, V + 0x120)
for i in range(8):
    op(0x42B9, V + 0x100 + 4 * i)
for i in range(12):
    op(0x42B9, V + 0x200 + 4 * i)
mw(0x20, V + 0x140), op(0x42B9, V), op(0x42B9, V + 0x2C), w(0x7C00), w(0x7A00)
w(0x46FC, 0x2000)
top = pc
op(0x52B9, V)
op(0x0685, 0x2346), op(0x0285, 0x1FFFE), w(0x2045), w(0xDC50)        # a word of the ROM: addi.l, andi.l, movea.l d5,a0, add.w (a0),d6
n = 0
for b, s in [(CFG['wram'] + 0x1000, 0x1000), *CFG['rams'], CFG['pal'], (CFG['spr'], 0x4000), *([(CFG['x1'] + 0x100, 0x2000)] if CFG['x1'] else []),
             *([(CFG['l0v'], 0x4000)] if CFG['l0v'] else []), *([(CFG['shr'], 0x800)] if CFG['shr'] else []), *([(CFG['prot'], 0x100)] if CFG['prot'] else [])]:
    touch(b, s, V + 0x200 + 4 * n)
    n += 1
if CFG['shr']:                                        # a word the 65C02 changes as well, on both sides at once now and then; its counters
    op(0x52B9, CFG['shr'] + 0xDFC)
    for i in range(8):
        op(0x3E39, CFG['shr'] + 0xE00 + 2 * i), op(0x33C7, V + 0x2C + 2 * i)
if C50:                                               # a byte to the 65C02 and its answer: the last one, added up
    op(0x33F9, V + 2), l(0xB00000)
    op(0x3E39, 0xB00000), op(0x33C7, V + 0x2C), op(0xDF79, V + 0x2E)
    op(0xDC79, 0xA00000), op(0xDC79, 0xA00008), op(0xDC79, 0xA00010)
if CFG['dsw']:
    op(0x3E39, CFG['dsw']), op(0x33C7, V + 0x24), op(0x3E39, CFG['dsw'] + 2), op(0x33C7, V + 0x26)
op(0x33C6, V + 0x28)
bra(0x6000, top)
assert pc < 0x10000, hex(pc)

# ---- the 65C02's program in the sub region at C000, which is also entry 0 of the window at 8000
SUB = 0x600000
code, lab, fix = bytearray(), {}, []


def b(*vs):
    code.extend(vs)


def ab(o6, a): b(o6, a & 255, a >> 8)
def label(n): lab[n] = 0xC000 + len(code)
def jump(o6, n): b(o6, 0, 0), fix.append((len(code) - 2, n, 2))
def br(o6, n): b(o6, 0), fix.append((len(code) - 1, n, 1))


BANK = 0x4000 if C50 else 0x1000
label('reset')
b(0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA9, 0x00), b(0x85, 0x10, 0x85, 0x11, 0x85, 0x12, 0x85, 0x13, 0x85, 0x14)   # sei cld ldx #ff txs lda #0 sta 10..14
if C50:                                               # the wave RAM filled above the stack, then 16 voices
    b(0xA2, 0x00), label('f'), b(0x8A, 0x0A, 0x49, 0x5B)                                                 # ldx #0; txa asl eor #
    for p in range(2, 16):
        b(0x69, 0x35 + p), ab(0x9D, 0x100 * p)
    b(0xE8), br(0xD0, 'f')
    for ch in range(16):
        for r, v in ((1, 0x77), (2, 0x40 + 9 * ch), (3, 1), (4, 0x10 + ch), (5, 0x80), (0, 1 if ch % 2 == 0 else 3)):
            b(0xA9, v), ab(0x8D, 0x1000 + 8 * ch + r)
    b(0xA9, 0x0A), ab(0x8D, 0x4000)                   # sound on
if TC:                                                # a chord on the YM2203, its three squares, and one voice of the YM3812
    b(0xA2, 0x00), label('y')
    for q in range(4):
        ab(0xBD, 0xC400 + 0x100 * q), ab(0x8D, (0x2000, 0x2001, 0x3000, 0x3001)[q]), jump(0x20, 'wait')
    b(0xE8, 0xE0, 100), br(0xD0, 'y')
b(0x58), label('main')                                # cli
b(0xE6, 0x10), br(0xD0, 'm1'), b(0xE6, 0x11), label('m1')                                                # a count of the loop
b(0xA5, 0x13, 0x0A, 0x0A, 0x65, 0x13, 0x69, 0x3B, 0x85, 0x13, 0xAA)                                      # lda 13; asl asl adc 13 adc # sta 13; tax
b(0x29, 0xF0) if not C50 else b(0x29, 0xF0, 0x09, 0x0E)
ab(0x8D, BANK), ab(0xBD, 0x8000), b(0x65, 0x14), ab(0x7D, 0xBF00), ab(0x7D, 0x6000 if not C50 else 0xD000), b(0x85, 0x14)
if not C50:
    ab(0xBD, 0x5000), b(0x65, 0x14), ab(0x9D, 0x5000), ab(0xBD, 0x5500), b(0x49, 0x81), ab(0x9D, 0x5500)
    ab(0xEE, 0x56FE)                                  # the word both sides change
    for r in range(3):
        ab(0xAD, 0x1000 + r), b(0x65, 0x14, 0x85, 0x14)
    ab(0xAD, 0x0800), b(0x18), ab(0x6D, 0x0801), ab(0x8D, 0x5704)
    b(0xA5, 0x11), ab(0x8D, 0x5700), b(0xA5, 0x12), ab(0x8D, 0x5701), b(0xA5, 0x15), ab(0x8D, 0x5702), b(0xA5, 0x14), ab(0x8D, 0x5703)
    if TC:                                            # the switches through the YM2203's ports
        b(0xA9, 0x0E), ab(0x8D, 0x2000), jump(0x20, 'wait'), ab(0xAD, 0x2001), ab(0x8D, 0x5705)
        b(0xA9, 0x0F), ab(0x8D, 0x2000), jump(0x20, 'wait'), ab(0xAD, 0x2001), ab(0x8D, 0x5706)
else:
    b(0xA5, 0x14), ab(0x9D, 0x0200)                   # a wave of the X1-010 changed
jump(0x4C, 'main')
label('wait'), b(*[0xEA] * 24), b(0x60)
label('irq'), b(0x48, 0xE6, 0x12)
if C50:
    b(0xA9, 0x0A), ab(0x8D, 0x4000)
else:
    b(0xA9, 0x00), ab(0x8D, 0x1000)
b(0x68, 0x40)
label('nmi'), b(0x48, 0xE6, 0x15)
if C50:
    ab(0xAD, 0x4000), b(0x18, 0x69, 0x03), ab(0x8D, 0xC000), b(0xA9, 0x06), ab(0x8D, 0x4000)
b(0x68, 0x40)
assert len(code) < 0x400
for p, n, k in fix:
    if k == 2:
        code[p:p + 2] = lab[n].to_bytes(2, 'little')
    else:
        d = lab[n] - (0xC000 + p + 1)
        assert -128 <= d < 128, n
        code[p] = d & 255
img[SUB + 0xC000:SUB + 0xC000 + len(code)] = code
if TC:
    fm = [(0x07, 0x38), (0x08, 0x0F), (0x09, 0x0C), (0x0A, 0x0A), (0x00, 0x55), (0x01, 1), (0x02, 0x90), (0x03, 2), (0x04, 0xF0), (0x05, 0)]
    for op4 in range(4):
        for r, v in ((0x30, 1 + op4), (0x40, 0x10 if op4 < 3 else 0), (0x50, 0x1F), (0x60, 0x05), (0x70, 0), (0x80, 0x0F)):
            fm += [(r + 4 * op4 + c, v) for c in range(3)]
    fm += [(0xB0, 0x04), (0xB1, 0x07), (0xA4, 0x22), (0xA0, 0x69), (0xA5, 0x23), (0xA1, 0x10), (0x28, 0xF0), (0x28, 0xF1)]
    pl = [(0x20, 0x21), (0x23, 0x21), (0x40, 0x10), (0x43, 0), (0x60, 0xF4), (0x63, 0xF4), (0x80, 0x0F), (0x83, 0x0F), (0xC0, 0x06), (0xA0, 0x98), (0xB0, 0x31)]
    n = 100
    assert len(fm) < n
    for i in range(n):
        x = (fm[i] if i < len(fm) else (0x27, 0)) + (pl[i] if i < len(pl) else (0x08, 0))
        for q in range(4):
            img[SUB + 0xC400 + 0x100 * q + i] = x[q]
for a, n in ((0xFFFA, 'nmi'), (0xFFFC, 'reset'), (0xFFFE, 'irq')):
    img[SUB + a:SUB + a + 2] = lab[n].to_bytes(2, 'little')
open(sys.argv[1], 'wb').write(img)

chip = bytearray(img)
half = 0x80000        # words in half of the region, gfx_half_words
for i in range(gs // 2):
    h = i >= half
    v = i - half if h else i
    d = (v >> 5) << 6 | ((v >> 4) & 1) << 5 | (v & 7) << 2 | h << 1 | ((v >> 3) & 1)
    if gb + 2 * d + 1 < len(chip):
        chip[gb + 2 * d:gb + 2 * d + 2] = img[gb + 2 * i:gb + 2 * i + 2]
chip[gb + gs:] = img[gb + gs:]           # what follows is loaded later
open(sys.argv[2], 'wb').write(chip)
