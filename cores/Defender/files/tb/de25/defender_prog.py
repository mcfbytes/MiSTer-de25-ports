#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A made-up ROM set and score file for defender_emu_tb.sv: small 6809 and 6800 programs that touch video RAM, palette,
# CMOS, the PIAs, the bank register and the sound board. No game data. usage: defender_prog.py OUTDIR SEED
import random, sys
O, seed = sys.argv[1], int(sys.argv[2])
r = random.Random(seed)
rom = bytearray(r.randrange(256) for _ in range(0x9000))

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
PUT = [0xA7, 0x80]                                    # STA ,X+

main = [lda(0), sta(0xD000),
        [0x8E, 0xC0, 0x00], lda(7), 'pal', PUT, [0x8B, 0x25], [0x8C, 0xC0, 0x10], ('rel', 0x26, 'pal'),
        # the PIAs: data direction first, then the data registers
        lda(0), sta(0xCC01), sta(0xCC00), sta(0xCC03), sta(0xCC05), sta(0xCC07), lda(0x3F), sta(0xCC02),
        lda(4), sta(0xCC01), sta(0xCC03), sta(0xCC05), sta(0xCC07), lda(0x5A), sta(0xA193), lda(0xA5), sta(0xA194),
        [0x8E, 0x00, 0x00], [0xCC, 0x31, 0x8E], 'fill', [0xED, 0x81], [0xC3, 0x01, 0x07], [0x8C, 0x24, 0x00], ('rel', 0x26, 'fill'),
        [0x8E, 0x24, 0x00], [0xCE, 0xC4, 0x00], [0x5F],             # X video, U CMOS, B the counter
        'loop',
        ldam(0xCC04), PUT, ldam(0xCC06), PUT, ldam(0xCC00), PUT, ldam(0xC800), PUT,
        [0xA6, 0xC5], PUT, ext(0x7C, 0xC420), [0x1F, 0x98], sta(0xCC02), ldam(0xA190), PUT, ldam(0xA191), PUT,
        ext(0xF7, 0xD000), ldam(0xC123), ext(0x7F, 0xD000), PUT, ext(0xF7, 0xC005), ext(0xF7, 0xA0BB),
        ldam(0xE000), PUT, ldam(0xF100), PUT,
        [0x5C], [0x8C, 0xBF, 0x00], ('rel', 0x25, 'loop'), [0x8E, 0x00, 0x00], ('rel', 0x20, 'loop')]
code = asm(0xD000, main)
rom[0x0000:len(code)] = code
rom[0x2FFE:0x3000] = bytes([0xD0, 0x00])              # the 6809's reset vector (F000 is at 2000)
for i in range(512):
    rom[0x7000 + i] = i & 255                         # CPU address to video address
    rom[0x7200 + i] = (i * 1) & 255                   # scan address to video address
snd = [lda(0xFF), sta(0x0400), lda(4), sta(0x0401), sta(0x0403),
       'loop', ext(0xF6, 0x0402), ext(0xF7, 0x0010), [0x8B, 0x11], ext(0xF8, 0x0010), [0x1B], sta(0x0400), ('rel', 0x20, 'loop')]
code = asm(0xF800, snd)
rom[0x8800:0x8800 + len(code)] = code
rom[0x8FFE:0x9000] = bytes([0xF8, 0x00])
open(O + '/rom.bin', 'wb').write(rom)
open(O + '/nv.bin', 'wb').write(bytes(r.randrange(256) for _ in range(256)))
open(O + '/nv2.bin', 'wb').write(bytes(r.randrange(256) for _ in range(256)))
