#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The made-up ROMs of tb/de25/psikyo_emu.sh: a 68020 program (palette, both tilemaps, row scroll, sprites, work RAM, inputs, sound
latch, ROM reads, the vblank interrupt) and a Z80 program (the board's sound chip, bank register, latch by NMI, timer interrupt).
usage: psikyo_prog.py OUTDIR MOD   (MOD: the .mra's board byte in hex: 02 SH201B, 01 KA302C, 0d SH404)"""
import random, sys
out, mod = sys.argv[1], int(sys.argv[2], 16)
random.seed(1945)
gun, sh = mod & 1, mod >> 3 & 1
SIZE = 0x4000
rom = bytearray(random.randrange(256) for _ in range(SIZE))
def w16(a, *v):
    for x in v:
        rom[a], rom[a + 1] = x >> 8 & 255, x & 255; a += 2
    return a
def w32(a, v): return w16(a, v >> 16, v & 0xFFFF)
for v in range(256): w32(4 * v, 0x340)
w32(0, 0x00FFF000); w32(4, 0x400); w32(4 * 28, 0x300)
w16(0x300, 0x52B9, 0x00FE, 0x0100, 0x4E73)              # vblank: count in work RAM; RTE
w16(0x340, 0x4E73)
TAB = 0x2000                                             # sprite records, then the display list
for i in range(768):
    y = (i * 29 & 0xFF) | (i % 5) << 9 | (i * 7 & 15 if i & 1 else 0) << 12
    x = (i * 37 % 320) | (i % 3) << 9 | (i * 3 & 15 if i & 2 else 0) << 12
    w16(TAB + 8 * i, y, x, random.randrange(65536) & 0xDFC1, random.randrange(65536))
for i in range(1024): w16(TAB + 0x1800 + 2 * i, 0xFFFF if i >= 72 else i * 5 % 768)
w16(TAB + 0x1FFE, 0x0000)
p = []
def lea(r, a): p.extend([0x41F9 | r << 9, a >> 16, a & 0xFFFF])
def fill(a, n, add): lea(0, a); p.extend([0x323C, n - 1, 0x30C0, 0x0640, add, 0x51C9, 0xFFF8])
def wr(a, v): p.extend([0x33FC, v, a >> 16, a & 0xFFFF])
p.extend([0x303C, 0x1234])
fill(0x600000, 0x1000, 0x1357)
fill(0x800000, 0x1000, 0x0B35); fill(0x802000, 0x1000, 0x2A6D)
p.extend([0x303C, 0]); fill(0x804000, 0x100, 1); p.extend([0x303C, 0]); fill(0x804200, 0x100, 3)
for a, v in ((0x402, 5), (0x406, 9), (0x40A, 17), (0x40E, 33), (0x412, 0x0000), (0x416, 0x0148)): wr(0x804000 + a, v)
lea(0, TAB); lea(1, 0x400000); p.extend([0x323C, 0x7FF, 0x22D8, 0x51C9, 0xFFFC])            # MOVE.L (A0)+,(A1)+
for i in range(16): wr(0xFE0200 + 2 * i, 0x5A00 + i if i < 15 else 0x00A5)                  # the score table: first byte 5A, last A5
p.extend([0x7E00, 0x46FC, 0x2000])                                                          # D7 = 0, interrupts on
top = len(p)
p.extend([0x5287])                                                                          # ADDQ.L #1,D7
for a, d in ((0xC00000, 0xFE0010), (0xC00004, 0xFE0014), (0xC00008, 0xFE0018)):
    p.extend([0x2039, a >> 16, a & 0xFFFF, 0x23C0, d >> 16, d & 0xFFFF])                    # MOVE.L a,D0; MOVE.L D0,d
p.extend([0x3007, 0x0240, 0x003F, 0x6608, 0x13C7, 0x00C0, 0x0011 if mod & 4 else 0x0013, 0x4E71])   # every 64th turn: MOVE.B D7,latch
p.extend([0x33C7, 0x0080, 0x4406, 0x33C7, 0x0080, 0x440A])                                  # scroll
lea(2, 0x1000); p.extend([0x7400, 0x323C, 0x001F, 0xD49A, 0x51C9, 0xFFFC])                  # D2 += (A2)+, 32 longs of ROM
p.extend([0x2602, 0xC6C7, 0x0083, 0x0000, 0x0001, 0x86FC, 0x0123, 0x4C02, 0x3000, 0xE9C2, 0x4108, 0x23C3, 0x00FE, 0x0020, 0x23C4, 0x00FE, 0x0024])
p.extend([0x3007, 0x0240, 0x00FF, 0xE748, 0x41F9, 0x0040, 0x0000, 0x5270, 0x0002])          # ADDQ.W #1,2(A0,D0.W): a sprite moves
p.extend([0x3039, 0x00FE, 0x0204, 0xD179, 0x0060, 0x0040])                                  # a score word into the palette
p.extend([0x6000, ((top - len(p) - 1) * 2) & 0xFFFF])
assert 0x400 + 2 * len(p) < 0x1000
w16(0x400, *p)
open(out + '/rom.hex', 'w').write(''.join('%02x\n' % b for b in rom))

z = bytearray(0x8000)
ports = (0x08, 0x09, 0x0A) if sh else (0x04, 0x04, 0x06) if gun else (0x00, 0x00, 0x02)     # port pairs' first addresses
A, B = ports[0], ports[2]
bank, lat, ack = (0, 0x10, 0x18) if sh else (0, 8, 12) if gun else (4, 8, 12)
ram = 0x8000 if gun else 0x7800
if sh:
    L = [(0x0A, 5, 3), (0x0C, 2, 0), (0x0C, 0xF8, 0), (0x0C, 0xF9, 0), (8, 2, 0xD0), (8, 4, 0x01)]
    for c in range(6): L += [(0x0C, 0x20 + c, c * 32 & 0xFE), (0x0C, 0x38 + c, 0x00 | c & 1), (0x0C, 0x50 + c, 1), (0x0C, 8 + c, c + 1), (0x0C, 0x68 + c, 0x80)]
else:
    L = [(A, 0, 0x55), (A, 1, 1), (A, 7, 0x3E), (A, 8, 0x0F), (A, 0x24, 0xF0), (A, 0x25, 0), (A, 0x26, 0xE0)]
    for o in range(4): L += [(A, 0x31 + 4 * o, 1 + o), (A, 0x41 + 4 * o, 8), (A, 0x51 + 4 * o, 0x1F), (A, 0x61 + 4 * o, 0), (A, 0x71 + 4 * o, 0), (A, 0x81 + 4 * o, 0x0F)]
    L += [(A, 0xA5, 0x22), (A, 0xA1, 0x69), (A, 0xB1, 0x07), (A, 0xB5, 0xC0), (A, 0x28, 0xF1)]
    L += [(A, 0x11, 0xC0), (A, 0x12, 0), (A, 0x13, 0), (A, 0x14, 0x40), (A, 0x15, 0), (A, 0x19, 0), (A, 0x1A, 0x80), (A, 0x1B, 0xF0), (A, 0x10, 0x90)]
    L += [(B, 1, 0x3F)]
    for c in range(6): L += [(B, 8 + c, 0xDF), (B, 0x10 + c, c * 4), (B, 0x18 + c, 0), (B, 0x20 + c, c * 4 + 9), (B, 0x28 + c, 0)]
    L += [(B, 0, 0x3F), (A, 0x27, 0x3F)]
def put(a, *b):
    for x in b: z[a] = x; a += 1
    return a
TB = 0x200
a = TB
for q in L: a = put(a, *q)
put(a, 0xFF)
sp = ram + (0x1F0 if gun else 0x7F0)
a = put(0, 0xF3, 0x31, sp & 255, sp >> 8, 0xED, 0x56, 0x21, TB & 255, TB >> 8)
lp = a
a = put(a, 0x7E, 0xFE, 0xFF, 0x28, 0x0C, 0x4F, 0x23, 0x7E, 0x23, 0xED, 0x79, 0x0C, 0x7E, 0x23, 0xED, 0x79)
a = put(a, 0x18, (lp - a - 2) & 255)
assert a == lp + 18
z[lp + 4] = 13                                           # JR Z over the rest of the loop
a = put(a, 0xFB, 0x0E, 0x00)
lp = a
a = put(a, 0x79, 0xE6, 0x30 if gun else 0x03, 0xD3, bank, 0x21, 0x00, 0x90, 0x7E, 0x32, (ram + 2) & 255, ram >> 8, 0xDB, A, 0x32, (ram + 3) & 255, ram >> 8, 0x0C)
a = put(a, 0x18, (lp - a - 2) & 255)
a = put(0x38, 0xF5, 0x3A, ram & 255, ram >> 8, 0xF5)
if sh: a = put(a, 0x3E, 4, 0xD3, 8, 0x3E, 0x80, 0xD3, 9, 0x3E, 4, 0xD3, 8, 0x3E, 1, 0xD3, 9)
else: a = put(a, 0x3E, 0, 0xD3, A, 0xF1, 0xF5, 0xD3, A + 1, 0x3E, 0x27, 0xD3, A, 0x3E, 0x3F, 0xD3, A + 1)
a = put(a, 0xF1, 0xF1, 0xFB, 0xED, 0x4D)
assert a <= 0x66
a = put(0x66, 0xF5, 0xDB, lat, 0x32, ram & 255, ram >> 8, 0xD3, ack, 0xF1, 0xED, 0x45)
open(out + '/z80.hex', 'w').write(''.join('%02x\n' % b for b in z))
