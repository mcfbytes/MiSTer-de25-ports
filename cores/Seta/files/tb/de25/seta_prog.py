#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for seta_emu.sh: noise for the graphics and samples and a small 68000 program of our own. No game data.
usage: seta_prog.py OUT CHIP GAME   GAME: 28 zombraid's board, 20 gundhara's, 9 stg's, 7 pairlove's (rtl/seta_board_cfg.sv)
OUT is the image as an MRA would give it, CHIP the same bytes at their places in the SDRAM (rtl/memory/gfx_swizzle.sv, written again)"""
import random
import sys

G = int(sys.argv[3])
rnd = random.Random(70 + G)
# end of the image, gfx1 (base, size), RAMs (base, bytes) read and written, the registers' places
CFG = {
    28: dict(size=0xE00000, gfx=(0x200000, 0x200000), wram=0x200000, rams=[(0x300000, 0x10000), (0x700000, 0x4000)], pal=(0x700400, 0xC00),
             l0v=0x800000, l1v=0x880000, l0c=0x900000, l1c=0x980000, spry=0xA00000, spr=0xB00000, x1=0xC00000, vregs=0x500002, inp=0x400000, dsw=0x600000, ack=0, prot=0),
    20: dict(size=0x1100000, gfx=(0x200000, 0x800000), wram=0x200000, rams=[(0x300000, 0x10000), (0x700000, 0x4000)], pal=(0x700400, 0xC00),
             l0v=0x800000, l1v=0x880000, l0c=0x900000, l1c=0x980000, spry=0xA00000, spr=0xB00000, x1=0xC00000, vregs=0x500002, inp=0x400000, dsw=0x600000, ack=0xF00000, prot=0),
    9: dict(size=0x500000, gfx=(0x100000, 0x100000), wram=0xF00000, rams=[(0xFFC000, 0x4000)], pal=(0x700000, 0x400),
            l0v=0x900000, l1v=0, l0c=0x800000, l1c=0, spry=0xD00000, spr=0xE00000, x1=0x100000, vregs=0x500002, inp=0xB00000, dsw=0x600000, ack=0, prot=0),
    7: dict(size=0x400000, gfx=(0x100000, 0x200000), wram=0xF00000, rams=[], pal=(0xB00000, 0x1000),
            l0v=0, l1v=0, l0c=0, l1c=0, spry=0xE00000, spr=0xC00000, x1=0xA00000, vregs=0, inp=0x500000, dsw=0x300000, ack=0, prot=0x900000),
}[G]
img = bytearray(rnd.randbytes(CFG['size']))
gb, gs = CFG['gfx']
for t in range(gb, gb + gs, 1024):        # some empty shapes, as in a game
    img[t:t + 256] = bytes(256)
pc = 0
V = CFG['wram'] + 0x8000                  # the program's own words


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


l(CFG['wram'] + 0x7FF0), l(0x1000)
for i in range(2, 64):
    l(0x300 + 0x40 * (i - 24) if 24 <= i < 32 else 0x700)
for lev in range(8):                                  # interrupts: counted for each level, the scrolls moved, the sprites' half turned over
    pc = 0x300 + 0x40 * lev
    op(0x52B9, V + 0x100 + 4 * lev)
    if CFG['ack']:
        mw(0, CFG['ack'])
    if CFG['l0c']:
        op(0x33F9, V + 0x100 + 4 * lev + 2), l(CFG['l0c'])
    if lev == 1:
        w(0x0A79, 0x0040), l(V + 0x140)               # eori.w #$40
        op(0x33F9, V + 0x140), l(CFG['spry'] + 0x602)
    w(0x4E73)
    assert pc <= 0x340 + 0x40 * lev
pc = 0x700
op(0x52B9, V + 0x120), w(0x4E73)                      # anything else: none may come
pc = 0x1000
w(0x46FC, 0x2700), op(0x203C, 0x3A7C5E11 + G)
fill(CFG['wram'], 0x1000)
for b, s in CFG['rams']:
    fill(b, 0x1000)
fill(*CFG['pal']), fill(CFG['spr'], 0x4000), fill(CFG['spry'], 0x600), fill(CFG['x1'], 0x4000)
for v in ('l0v', 'l1v'):
    if CFG[v]:
        fill(CFG[v], 0x4000)
for v in ('l0c', 'l1c'):
    if CFG[v]:
        mw(0x35, CFG[v]), mw(0x11, CFG[v] + 2), mw(0, CFG[v] + 4)
if CFG['prot']:
    fill(CFG['prot'], 0x400)
for ch in range(16):                                  # voices: even ones play samples, odd ones a wave with an envelope
    b = CFG['x1'] + 16 * ch
    for r, v in ((1, 0x77), (2, 0x40 + 9 * ch), (3, 1), (4, 0x10 + ch), (5, 0x80)):
        mw(v, b + 2 * r)
    mw(1 if ch % 2 == 0 else 3, b)
if CFG['vregs']:
    mw(0, CFG['vregs'])
for i, v in enumerate((0x00, 0x20 if G != 9 else 0x00, 0, 0)):      # the sprites' control bytes; stg's lets the chip copy the list
    mw(v, CFG['spry'] + 0x600 + 2 * i)
op(0x42B9, V + 0x120)
for i in range(8):
    op(0x42B9, V + 0x100 + 4 * i)
for i in range(12):
    op(0x42B9, V + 0x200 + 4 * i)
mw(0x20, V + 0x140), op(0x42B9, V), w(0x7C00), w(0x7A00)
w(0x46FC, 0x2000)
top = pc
op(0x52B9, V)
op(0x0685, 0x2346), op(0x0285, 0x1FFFE), w(0x2045), w(0xDC50)        # a word of the ROM: addi.l, andi.l, movea.l d5,a0, add.w (a0),d6
n = 0
for b, s in [(CFG['wram'] + 0x9000, 0x4000), *CFG['rams'], CFG['pal'], (CFG['spr'], 0x4000), (CFG['x1'] + 0x100, 0x3E00),
             *[(CFG[v], 0x4000) for v in ('l0v', 'l1v') if CFG[v]], *([(CFG['prot'], 0x400)] if CFG['prot'] else [])]:
    s = s if s & (s - 1) == 0 else 0x800
    touch(b, s, V + 0x200 + 4 * n)
    n += 1
op(0xDC79, CFG['inp']), op(0xDC79, CFG['inp'] + 2), op(0xDC79, CFG['inp'] + 4), op(0xDC79, CFG['dsw'])
op(0x3E39, CFG['dsw']), op(0x33C7, V + 0x24), op(0x3E39, CFG['dsw'] + 2), op(0x33C7, V + 0x26), op(0x33C6, V + 0x28)
if G == 28:
    op(0x3E39, 0x300102), op(0x33C7, V + 0x2A)        # a word of the save file
    mw(0xA3, 0x3000F0), mw(0x5A, 0x300104), mw(0xFFFF, 0x3000F0)
bra(0x6000, top)
assert pc < 0x10000, hex(pc)
open(sys.argv[1], 'wb').write(img)

chip = bytearray(img)
half = {28: 0x80000, 20: 0x200000, 9: 0x40000, 7: 0x40000}[G]        # words in half of the region, gfx_half_words
for i in range(gs // 2):
    h = i >= half
    v = i - half if h else i
    d = (v >> 5) << 6 | ((v >> 4) & 1) << 5 | (v & 7) << 2 | h << 1 | ((v >> 3) & 1)
    if gb + 2 * d + 1 < len(chip):
        chip[gb + 2 * d:gb + 2 * d + 2] = img[gb + 2 * i:gb + 2 * i + 2]
chip[gb + gs:] = img[gb + gs:]           # what follows is loaded later
open(sys.argv[2], 'wb').write(chip)
