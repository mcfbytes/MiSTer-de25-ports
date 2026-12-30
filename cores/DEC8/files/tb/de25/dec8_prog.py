#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for dec8_emu.sh: noise for the graphics and small programs of our own (6809s, 8051, 6502). No game data.
usage: dec8_prog.py OUTFILE MACHINE   (0 Last Mission, 1 Gondomania, 2 SRD: whose memory map the programs use)"""
import random
import sys

M = int(sys.argv[2])
rnd = random.Random(7 + M)
img = bytearray(rnd.getrandbits(8) for _ in range(0x208000))
for t in range(0x100000, 0x208000, 640):      # some empty shapes, as in a game
    img[t:t + 128] = bytes(128)
base = pc = 0


def at(b, a):
    global base, pc
    base, pc = b, a


def o(code, *args):
    """hex opcode bytes, then (value, bytes) operands, high byte first"""
    global pc
    b = bytes.fromhex(code)
    for v, n in args:
        b += (v & (256 ** n - 1)).to_bytes(n, 'big')
    img[base + pc:base + pc + len(b)] = b
    pc += len(b)


def w(v): return (v, 2)
def b1(v): return (v, 1)
def lda(v): o('86', b1(v))
def sta(a): o('B7', w(a))
def ldaa(a): o('B6', w(a))
def inc(a): o('7C', w(a))
def lbra(to): o('16', w(to - pc - 3))


def lcg(v):                                   # D = 5 D + 13849 at v
    o('FC', w(v)), o('5849'), o('5849'), o('F3', w(v)), o('C3', w(13849)), o('FD', w(v))


def fill(src, dst, size):
    o('8E', w(src)), o('CE', w(dst))
    top = pc
    o('A680'), o('A7C0'), o('1183', w(dst + size)), o('26', b1(top - pc - 2))


def poke(v, hi, mask, low=0xFF):              # an exclusive or with v+8 on a byte of the RAM at hi
    lcg(v)
    o('84', b1(mask)), o('8B', b1(hi)), o('C4', b1(low)), o('1F01'), ldaa(v + 8), o('A884'), o('A784')


def romread(v):                               # a byte of the banked ROM into v+8
    lcg(v), o('84', b1(0x3F)), o('8A', b1(0x40)), o('1F01'), o('A684'), sta(v + 8)


SPR, FIX, BG, PAL, PALX, PALN, REGIONS = [
    (0x2800, 0x2000, 0x3800, 0x1000, 0x1400, 0x400, [(0x20, 7), (0x28, 7), (0x38, 7), (0x10, 3), (0x14, 3)]),
    (0x3000, 0x1800, 0x2000, 0x2800, 0x2C00, 0x400, [(0x18, 7), (0x30, 7), (0x20, 7), (0x28, 3), (0x2C, 3)]),
    (0x0600, 0x0800, 0x1400, 0x2800, 0x3000, 0x090, [(0x08, 7), (0x06, 1), (0x14, 3), (0x28, 0, 0x7F), (0x30, 0, 0x7F)])][M]
SPRN, BGN = (0x800, 0x800) if M < 2 else (0x200, 0x400)

# ---- main CPU: V 0120, counters 0110-0117, scores 0190-01BF and 01C0-01C7
V = 0x0120
for vec in range(0xFFF0, 0x10000, 2):
    at(0, vec), o('', w(0xE700))
at(0, 0xE700), o('3B')
at(0, 0xFFFE), o('', w(0xE000)), at(0, 0xFFFC), o('', w(0xE400)), at(0, 0xFFF8), o('', w(0xE500)), at(0, 0xFFF6), o('', w(0xE600))
at(0, 0xE400), inc(0x0111)                                                            # NMI: vertical blank
if M == 1:
    lda(0), sta(0x3828), lda(4), sta(0x3828)
if M == 2:
    sta(0x1804)
o('3B')
at(0, 0xE500)                                                                          # IRQ
if M == 0:
    sta(0x1801), inc(0x0113), o('3B')
else:
    o('FC', w(0x3838)), o('FD', w(0x0114)), ldaa(0x0130), o('84', b1(0xFE)), sta(0x3830), ldaa(0x0130), sta(0x3830), inc(0x0113), o('3B')
at(0, 0xE600), o('7C', w(0x0117)), o('7F', w(0x1802)), o('3B')                         # FIRQ from the 8051: no register changes
at(0, 0xE000)
o('1A50'), o('10CE', w(0x05F0))
if M == 0:
    lda(0x00), sta(0x180D)                                                             # the sub CPU waits
lda(0), sta({0: 0x1807, 1: 0x3830, 2: 0x2001}[M])
for a in range(0x0110, 0x0130):
    o('7F', w(a))
fill(0x9000, FIX, 0x800), fill(0x9800, SPR, SPRN), fill(0xA100, BG, BGN), fill(0xA900, PAL, PALN), fill(0xAD00, PALX, PALN)
fill(0xB000, 0x0190, 0x38)                                                             # the default scores
lda(0x41), sta(0x0190), lda(0x50), sta(0x01B7), lda(0x11), sta(0x01C0), lda(0x22), sta(0x01C7)
if M == 0:
    lda(0x80), sta(0x180D)
if M == 1:
    lda(0x03), sta(0x0130), sta(0x3830)
o('1CAF')
loop = pc
romread(V)
for r in REGIONS:
    poke(V, *r)
lcg(V)
if M == 0:
    o('F7', w(0x1809)), o('F7', w(0x180B)), o('84', b1(0x6F)), o('8A', b1(0x80)), sta(0x180D)
    ldaa(0x1800), o('B8', w(0x1801)), sta(0x0118), ldaa(0x1803), sta(0x0119)
    ldaa(0x1802), o('84', b1(0x80)), o('B1', w(0x0112)), o('27', b1(17)), sta(0x0112)  # vertical blank came or went
    at0 = pc
    o('4D'), o('27', b1(9 + 2)), inc(0x0111), sta(0x1805), sta(0x1804), o('1212')
    assert pc == at0 + 14
    o('121212')
elif M == 1:
    o('F7', w(0x3818)), o('F7', w(0x3820)), o('84', b1(0xF0)), o('8A', b1(0x03)), sta(0x0130), sta(0x3830)
    o('C4', b1(0x03)), o('F7', w(0x3828)), o('FC', w(0x380A)), o('FD', w(0x0118)), o('FC', w(0x380E))
else:
    sta(0x1805), o('F7', w(0x1806)), o('FC', w(0x3801)), o('FD', w(0x0118))
    o('FC', w(0x2000)), o('FD', w(0x0114))
inc(0x011A), ldaa(0x011A), o('84', b1(0x07)), o('1026', w(loop - pc - 4))              # each 8th time: a command for the 8051
if M == 0:
    o('FC', w(0x1806)), o('FD', w(0x0114))
lcg(V), o('F7', w({0: 0x180F, 1: 0x383B, 2: 0x1801}[M])), sta({0: 0x180E, 1: 0x383A, 2: 0x1800}[M])
ldaa(0x011A), o('84', b1(0x1F)), o('1026', w(loop - pc - 4))                           # each 32nd time: a sound and a score
ldaa(V), sta({0: 0x180C, 1: 0x3810, 2: 0x2000}[M]), inc(0x019A), lbra(loop)
assert pc < 0xE400

# ---- sub CPU of machine 0: V 0220, counters 0211, 0213
S = 0x50000
for vec in range(0xFFF0, 0x10000, 2):
    at(S, vec), o('', w(0xE700))
at(S, 0xE700), o('3B')
at(S, 0xFFFE), o('', w(0xE000)), at(S, 0xFFF8), o('', w(0xE500)), at(S, 0xFFF6), o('', w(0xE600))
at(S, 0xE500), sta(0x1800), inc(0x0211), sta(0x1803), o('3B')                          # its IRQ asks for the main CPU's
at(S, 0xE600), inc(0x0213), o('7F', w(0x1802)), o('3B')
at(S, 0xE000), o('1A50'), o('10CE', w(0x0BF0))
for a in range(0x0210, 0x0230):
    o('7F', w(a))
o('1CAF')
loop = pc
romread(0x0220), poke(0x0220, 0x30, 7), poke(0x0220, 0x38, 7), poke(0x0220, 0x28, 7), inc(0x021A), lbra(loop)

# ---- the 8051: answers each command and uses its harder instructions
C = 0x80000
at(C, 0), o('0130'), at(C, 0x13), o('020080')
at(C, 0x30), o('758130'), o('7800'), o('758920'), o('758C9C'), o('D28C'), o('D28A'), o('75A884'), o('120100'), o('80FB')
at(C, 0x80), o('C0E0'), o('C0D0'), o('7580FF')
if M != 2:
    o('7590FF')
o('C2A4'), o('E580'), o('D2A4'), o('6433'), o('2B'), o('FB'), o('C2A5'), o('E580' if M == 2 else 'E590'), o('D2A5'), o('FC')
o('EB'), o('F580'), o('C2A6'), o('D2A6'), o('EC'), o('F4'), o('F580' if M == 2 else 'F590'), o('C2A7'), o('D2A7')
o('C2A1'), o('D2A1'), o('C2A2'), o('D2A2'), o('D0D0'), o('D0E0'), o('32')
assert pc < 0x100
at(C, 0x100)
o('E8'), o('08'), o('75F007'), o('84'), o('C0E0'), o('E5F0'), o('75F01D'), o('A4'), o('25F0'), o('D0F0'), o('25F0'), o('D4'), o('F9')
o('E8'), o('547F'), o('4440'), o('F9'), o('EB'), o('F7'), o('E7'), o('900200'), o('E8'), o('93'), o('F5F0'), o('E58A'), o('22')

# ---- the 6502: machine 2's has bits 5 and 6 of each opcode exchanged
A = 0x60000
YM, OPL, LATCH = (0x0800, 0x1000, 0x3000) if M == 0 else (0x2000, 0x4000, 0x6000)


def s(op, *v):
    if M == 2:
        op = (op & 0x9F) | ((op & 0x20) << 1) | ((op & 0x40) >> 1)
    o('%02x' % op, *[b1(x) for x in v])


def s16(op, a): s(op, a & 255, a >> 8)
def chip(c, r, v): s(0xA9, r), s16(0x8D, c), s(0xA9, v), s16(0x8D, c + 1), s16(0x20, 0xC800)


at(A, 0xFFFA), o('00C900C000CA')      # NMI C900, reset C000, IRQ CA00
at(A, 0xC800), s(0xA0, 12), s(0x88), s(0xD0, 0xFD), s(0x60)
at(A, 0xC900), s(0x48), s16(0xAD, LATCH), s(0x85, 0x22), s(0xE6, 0x21), s(0x68), s(0x40)
at(A, 0xCA00), s(0x48), s(0xA9, 0x27), s16(0x8D, YM), s(0xA9, 0x15), s16(0x8D, YM + 1), s(0xE6, 0x20), s(0x68), s(0x40)
at(A, 0xC000), s(0x78), s(0xA2, 0xFF), s(0x9A), s(0xD8), s(0xA9, 0)
for z in range(0x10, 0x24):
    s(0x85, z)
for r, v in [(7, 0x38), (0, 0x40), (1, 1), (2, 0x93), (3, 0), (8, 0x0F), (9, 0x0C), (10, 0x1F), (6, 9), (11, 0x80), (13, 0x0E), (0x24, 0xE0), (0x25, 0),
             (0xB0, 0x07), (0xA4, 0x22), (0xA0, 0x69)] + [(r + 4 * k, v) for k in range(4) for r, v in
             ((0x30, 1 + k), (0x40, 8), (0x50, 0x1F), (0x60, 5), (0x70, 2), (0x80, 0x17))] + [(0x28, 0xF0), (0x27, 0x15)]:
    chip(YM, r, v)
for r, v in [(0x01, 0x20), (0x20, 0x21), (0x23, 0x22), (0x40, 0x10), (0x43, 0x00), (0x60, 0xF3), (0x63, 0xF4), (0x80, 0x25), (0x83, 0x26), (0xE0, 1), (0xE3, 2),
             (0xC0, 0x06), (0xA0, 0x98), (0xB0, 0x2D)]:
    chip(OPL, r, v)
s(0x58)
loop = pc
s(0xA5, 0x10), s(0x0A), s(0x0A), s(0x18), s(0x65, 0x10), s(0x69, 0x35), s(0x85, 0x10), s(0xAA), s16(0xBD, 0x9000), s(0x45, 0x11), s(0x85, 0x11)
s16(0x9D, 0x0300), s16(0xBD, 0x0300), s(0xE6, 0x12), s(0xD0, loop - pc - 2 & 255)
s(0x78), s(0xA9, 0xA0), s16(0x8D, YM), s(0xA5, 0x22), s16(0x8D, YM + 1), s(0x58)         # a new pitch from the last command
s16(0x20, 0xC800), s(0xA9, 0xA0), s16(0x8D, OPL), s(0xA5, 0x11), s16(0x8D, OPL + 1), s16(0x4C, loop)
assert pc < 0xC800
open(sys.argv[1], 'wb').write(img)
