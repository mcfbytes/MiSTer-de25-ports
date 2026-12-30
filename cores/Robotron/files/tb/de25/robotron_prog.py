#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Made-up ROM sets and score files for robotron_emu_tb.sv: small 6809 and 6800 programs that touch video RAM, palette, CMOS,
# the PIAs, the bank and control register, the blitter and the sound board with its speech decoder. No game data.
# usage: robotron_prog.py OUTDIR SEED
import random, sys
O, seed = sys.argv[1], int(sys.argv[2])
r = random.Random(seed)

def asm(org, src):
    """src: byte lists, 'label:' strings and ('rel', opcode, label) branches"""
    lab, pc = {}, org
    for s in src:
        if isinstance(s, str): lab[s] = pc
        elif isinstance(s, tuple): pc += 2
        else: pc += len(s)
    out = bytearray()
    for s in src:
        if isinstance(s, str): continue
        if isinstance(s, tuple):
            d = lab[s[2]] - (org + len(out) + 2)
            assert -128 <= d < 128, s
            out += bytes([s[1], d & 255])
        else: out += bytes(s)
    return out

def ext(op, a): return [op, a >> 8, a & 255]
def lda(v): return [0x86, v]
def sta(a): return ext(0xB7, a)
def ldam(a): return ext(0xB6, a)
def stb(a): return ext(0xF7, a)
def put(a): return [*ext(0xB6, a), 0xA7, 0x80]        # LDA a ; STA ,X+

main = [[0x10, 0xCE, 0xBF, 0x00],
        [0x8E, 0xC0, 0x00], lda(7), 'pal', [0xA7, 0x80], [0x8B, 0x25], [0x8C, 0xC0, 0x10], ('rel', 0x26, 'pal'),
        # the PIAs: control first for the data direction, then the data registers
        lda(0), sta(0xC805), sta(0xC807), sta(0xC80D), sta(0xC80F), sta(0xC804), sta(0xC806), sta(0xC80C), lda(0xFF), sta(0xC80E),
        lda(4), sta(0xC805), sta(0xC807), sta(0xC80D), sta(0xC80F),
        lda(0), sta(0xC900),
        [0x8E, 0x00, 0x00], [0xCC, 0x31, 0x8E], 'fill', [0xED, 0x81], [0xC3, 0x01, 0x07], [0x8C, 0x20, 0x00], ('rel', 0x26, 'fill'),
        [0x8E, 0x20, 0x00], [0xCE, 0xCC, 0x00], [0x5F],             # X video, U CMOS, B the counter
        'loop',
        put(0xC804), put(0xC806), put(0xC80C), put(0xCB00),
        [0xA6, 0xC5], [0xA7, 0x80], ext(0x7C, 0xCC20), stb(0xC80E), put(0xCC20),
        # the banked area with the ROM and with the RAM over it
        [0x1F, 0x98], [0x84, 0x07], sta(0xC900), put(0x1234), put(0x5234), put(0xD123), lda(0), sta(0xC900),
        # the blitter: a 9 x 5 block from the ROM area to the screen, with the bytes and flags of this round
        lda(1), sta(0xC900), stb(0xCA01), lda(0x10), sta(0xCA02), stb(0xCA03), lda(0x30), sta(0xCA04), stb(0xCA05),
        lda(0x0C), sta(0xCA06), lda(0x01), sta(0xCA07), [0x1F, 0x98], [0x84, 0x3F], sta(0xCA00), lda(0), sta(0xC900),
        [0x5C], [0x8C, 0x90, 0x00], ('rel', 0x25, 'loop'), [0x8E, 0x20, 0x00], ('rel', 0x20, 'loop')]
code = asm(0xE000, main)        # E000: in Sinistar D000 is RAM
snd = [lda(0), sta(0x0401), sta(0x0403), lda(0xFF), sta(0x0400), lda(0x3C), sta(0x0401), lda(0x3C), sta(0x0403),
       'loop', ext(0xF6, 0x0402), ext(0xF7, 0x0010), [0x8B, 0x11], ext(0xF8, 0x0010), [0x1B], sta(0x0400),
       # the speech decoder: its clock is CB2, its data CA2; the speech ROM is read on the way
       ldam(0xB123), [0x36], lda(0x34), sta(0x0403), [0x32], [0x2B, 0x07], lda(0x34), sta(0x0401), [0x20, 0x05], lda(0x3C), sta(0x0401),
       lda(0x3C), sta(0x0403), ('rel', 0x20, 'loop')]
scode = asm(0xF000, [[0x8E, 0x00, 0x7F]] + snd)        # LDS first: PSHA and PULA are used

def image(size):
    rom = bytearray(r.randrange(256) for _ in range(size))
    rom[0xA000:0xA000 + len(code)] = code              # E000
    rom[0xBFF0:0xC000] = bytes([0xE0, 0x00]) * 8       # the 6809's vectors (FFF0)
    rom[0xC000:0xC000 + len(scode)] = scode
    rom[0xCFF8:0xD000] = bytes([0xF0, 0x00]) * 4       # the 6800's vectors
    for i in range(512):
        rom[0xD400 + i] = i & 255                      # CPU address to video address
        rom[0xD600 + i] = i & 255
    return rom

open(O + '/rom.bin', 'wb').write(image(0x12800))
open(O + '/blaster.bin', 'wb').write(image(0x50000))
for n in ('nv', 'nv2'):
    open(O + '/%s.bin' % n, 'wb').write(bytes(r.randrange(256) for _ in range(1024)))
