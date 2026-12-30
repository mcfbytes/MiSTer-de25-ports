#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Made-up ROMs for smashtv_emu.sh: a TMS34010 program that uses every device of the game board, a 6809 program that uses every
# device of the sound board, noise for the rest. usage: smashtv_prog.py OUT_PREFIX smashtv|totcarn SEED   writes OUT_PREFIX0, 1, 2
import random
import sys

out, tot, rnd = sys.argv[1], sys.argv[2] == 'totcarn', random.Random(int(sys.argv[3]))
BASE = 0xFFC00000 if tot else 0xFFE00000
prog = bytearray(rnd.randbytes(0x80000 if tot else 0x40000))
pc = 0                                  # in words


def w(*v):
    global pc
    for x in v:
        prog[2 * pc:2 * pc + 2] = (x & 0xFFFF).to_bytes(2, 'little')
        pc += 1


def lng(op, v): w(op, v, v >> 16)
def movi(v, r): lng(0x09E0 | r, v)
def st(r, a, f=0): lng(0x0580 | f << 9 | r, a)            # MOVE Rr,@a,f
def ld(a, r, f=0): lng(0x05A0 | f << 9 | r, a)            # MOVE @a,Rr,f
def sti(r, p, f=0): w(0x8000 | f << 9 | r << 5 | p)       # MOVE Rr,*Rp,f
def ldi(p, r, f=0): w(0x8400 | f << 9 | p << 5 | r)       # MOVE *Rp,Rr,f
def stp(r, p, f=0): w(0x9000 | f << 9 | r << 5 | p)       # MOVE Rr,*Rp+,f
def ldp(p, r, f=0): w(0x9400 | f << 9 | p << 5 | r)       # MOVE *Rp+,Rr,f
def add(s, d): w(0x4000 | s << 5 | d)
def xor(s, d): w(0x5600 | s << 5 | d)
def mov(s, d): w(0x4C00 | s << 5 | d)
def addi(v, r): lng(0x0B20 | r, v)
def andi(v, r): lng(0x0B80 | r, ~v)
def addk(k, r): w(0x1000 | (k & 31) << 5 | r)
def rl(k, r): w(0x3000 | k << 5 | r)
def jr(cc, to): w(0xC000 | cc << 8, to - pc - 2)          # 0 always, 10 equal, 11 not equal
def dsj(r, to): w(0x0D80 | r, to - pc - 2)
def addr(word): return (BASE + word * 16) & 0xFFFFFFFF


def rand():                             # A0 = the next number of a simple generator
    addi(0x9E3779B9, 0), rl(7, 0), xor(2, 0), addi(0x3C6EF35F, 2)


def ptr(base, mask, r):                 # Rr = base + (random & mask)
    rand(), mov(0, r), andi(mask, r), addi(base, r)


SUM = 5
B = 0x10                                # a register of the B file
w(0x0360)                               # DINT
movi(0x010FFF00, 15), w(0x0550), w(0x0760)            # SP; field 0 = 16 bits, field 1 = 32
movi(0x12345678, 0), movi(0x0F1E2D3C, 2), movi(0, SUM), movi(0, 6)
st(6, 0x01080000), st(6, 0x01080020), st(6, 0x01080040, 1), st(6, 0x01080060)
movi(0x20, 1), st(1, 0x01F00000)
movi(0x01800000, 3), movi(1024, 4)                    # the palette, two entries at a time
k = pc
rand(), stp(0, 3, 1), dsj(4, k)
movi(0x001FE000, 3), movi(256, 4)                     # lines 510 and 511, the source of the erased lines
k = pc
rand(), stp(0, 3, 1), dsj(4, k)
movi(0xFFFC, 1), st(1, 0xC0000090), movi(0x0010, 1), st(1, 0xC0000080), movi(150, 1), st(1, 0xC00000A0)
movi(0x0402, 1), st(1, 0xC0000110), w(0x0D60)         # INTENB: display and blitter; EINT
movi(0xFE00, 1), st(1, 0x01E00000), movi(0x01FF, 1), st(1, 0x01E00000)
loop = pc
addk(1, 6), st(6, 0x01080000)
for n in range(3):                                    # sprites and fills
    k = pc
    ld(0x01A00000, 1), andi(0x8000, 1), jr(11, k)
    rand(), mov(0, 1), andi(0x7FFF8, 1), addi(0x02000000, 1), st(1, 0x01A00020, 1)
    rand(), mov(0, 1), andi(0x00FF01FF, 1), st(1, 0x01A00040, 1)
    rand(), mov(0, 1), andi(0x000F003F, 1), addi(0x00010001, 1), st(1, 0x01A00060, 1)
    rand(), mov(0, 1), andi(0x003F00FF, 1), st(1, 0x01A00080, 1)
    rand(), mov(0, 1), andi(0x001F001F if n else 0x00000012, 1), addi(0x00008000 if n else 0x00008002, 1), st(1, 0x01A00000, 1)
    # beside the blitter: work RAM at any bit, both ways
    ptr(0x01000000, 0x7FFFF, 3), sti(0, 3, 1), ldi(3, 4, 1), add(4, SUM)
    ptr(0x01000000, 0x7FFFF, 3), sti(0, 3), ptr(0x01000000, 0x7FFFF, 3), ldi(3, 4, 1), add(4, SUM)
    ptr(BASE, 0x1FFFE0, 3), ldi(3, 4, 1), add(4, SUM)
    # the picture's RAM: four pixels and two, read back, both planes
    ptr(0, 0x1FFFF8, 3), sti(0, 3, 1), ldi(3, 4, 1), add(4, SUM)
    ptr(0, 0x1FFFF8, 3), sti(0, 3), ptr(0, 0x1FFFF8, 3), ldi(3, 4, 1), add(4, SUM)
rand(), mov(0, 1), andi(0xE0, 1), st(1, 0x01F00000), ld(0x01F00000, 4), add(4, SUM)     # plane and page of the CMOS RAM
ptr(0x01400000, 0xFFE0, 3), sti(0, 3, 1), ldi(3, 4, 1), add(4, SUM)
ptr(0x01400000, 0xFFF0, 3), sti(0, 3), ldi(3, 4), add(4, SUM)
ptr(0x01400000, 0xFFE0, 3), ldi(3, 4, 1), add(4, SUM)
ptr(0, 0x1FFFF8, 3), sti(0, 3, 1), ldi(3, 4, 1), add(4, SUM)
movi(0x20, 1), st(1, 0x01F00000)
ptr(0x02000000, 0x7FFE0, 3), ldi(3, 4, 1), add(4, SUM), ldi(3, 4), add(4, SUM)          # graphics through the CPU's window
for a in (0x01C00000, 0x01C00010, 0x01C00020, 0x01C00030, 0x01C00060, 0x01A00040, 0xC00001C0, 0xC00001D0):
    ld(a, 4), add(4, SUM)
rand(), mov(0, 1), andi(0x0F00, 1), st(1, 0x01C00060)
ptr(0x01800000, 0xFFE0, 3), ldi(3, 4, 1), add(4, SUM), rand(), sti(0, 3, 1)
rand(), mov(0, 1), andi(0x7F, 1), addi(0xFD00, 1), st(1, 0x01E00000), addi(0x200, 1), st(1, 0x01E00000)
st(SUM, 0x01080040, 1)
rand(), mov(0, 1), andi(0x3F0, 1), xor(6, 1), andi(0xFFF0, 1), addi(0xC, 1), st(1, 0xC0000090)   # the picture scrolls
jr(0, loop)
isr = pc                                # the display interrupt, B0 only
ld(0x01080020, B), w(0x1000 | 1 << 5 | B), st(B, 0x01080020), lng(0x09E0 | B, 0), st(B, 0xC0000120), w(0x0940)
blt = pc                                # the blitter's: a write to its command ends the request
ld(0x01080060, B), w(0x1000 | 1 << 5 | B), st(B, 0x01080060), lng(0x09E0 | B, 0), st(B, 0x01A00000), w(0x0940)
if pc > 0x8000:
    sys.exit('smashtv_prog: the program is too long')
for vec, to in ((0xFFFFFFE0, 0), (0xFFFFFEA0, isr), (0xFFFFFFC0, blt)):
    pc = (vec - BASE) // 16
    w(addr(to), addr(to) >> 16)

# ---- the 6809
S = {}
code = bytearray()
org = 0xC000 if tot else 0x8000


def o(h, v=None):
    code.extend(bytes.fromhex(h))
    if v is not None:
        code.extend((v & 0xFFFF).to_bytes(2, 'big'))


def here(): return org + len(code)
def back(op, to): o(op + '%02X' % ((to - here() - 2) & 255))


def ymw(r, v):                          # one register of the YM2151, after its busy flag
    k = here()
    o('B6', YM + 1), back('2B', k)
    o('86%02X' % r), o('B7', YM), o('86%02X' % v), o('12'), o('12'), o('B7', YM + 1)


YM = 0x2400 if tot else 0x2000
o('1A50'), o('10CE', 0x07F0), o('4F'), o('1F8B')
for a in range(0x10, 0x20):
    o('B7', a)
if not tot:                             # the PIA: port A out, B in, CA1 and CB1 interrupt
    o('7F', 0x4001), o('7F', 0x4003), o('86FF'), o('B7', 0x4000), o('7F', 0x4002), o('8607'), o('B7', 0x4001), o('8605'), o('B7', 0x4003)
for r, v in ((0x20, 0xC7), (0x28, 0x4C), (0x40, 0x01), (0x60, 0x08), (0x68, 0x10), (0x70, 0x08), (0x78, 0x00), (0x80, 0x1F), (0x88, 0x1F),
             (0x90, 0x1F), (0x98, 0x1F), (0xE0, 0x0F), (0xE8, 0x0F), (0xF0, 0x0F), (0xF8, 0x0F), (0x08, 0x78), (0x10, 0xF0), (0x14, 0x15)):
    ymw(r, v)
o('1CAF')
main = here()
o('7C', 0x0010), o('B6', 0x0010), o('8E', 0x4000 if tot else 0x9000), o('3A'), o('F6', 0x0012), o('3A'), o('A684'), o('BB', 0x0011), o('B7', 0x0011)
o('8E', 0x0100), o('F6', 0x0010), o('3A'), o('A784'), o('E684'), o('FB', 0x0013), o('F7', 0x0013)
if tot:
    o('B6', 0x0011), o('B7', 0x2800), o('B7', 0x3C00), o('8407'), o('B7', 0x2000), o('B7', 0x3400), o('B6', 0x2C00), o('BB', 0x0013), o('B7', 0x0013)
    o('F6', 0x0010), o('2606'), o('8681'), o('B7', 0x2C00), o('12')
    o('F6', 0x0010), o('C101'), o('2605'), o('8610'), o('B7', 0x2C00)
    o('B6', 0x0010), o('8E', 0xFC04), o('841F'), o('A786'), o('E686'), o('F7', 0x0014)
else:
    o('B6', 0x0011), o('B7', 0x4000), o('B7', 0x6000), o('B7', 0x6800), o('8404'), o('B7', 0x7800)
o('7E', main)
firq = here()                           # the YM2151's timer, about every 1 ms; A and CC alone are saved
o('3402')
if not tot:
    o('B6', 0x4000)
o('7C', 0x0015), o('8614'), o('B7', YM), o('8615'), o('12'), o('12'), o('B7', YM + 1), o('3502'), o('3B')
cmd = here()                            # a command from the game board
o('B6', 0x3000 if tot else 0x4002), o('B7', 0x0012), o('7C', 0x0016), o('3B')
if len(code) > 0x700:
    sys.exit('smashtv_prog: the 6809 program is too long')
snd = bytearray(rnd.randbytes(0x50000 if tot else 0x20000))
starts = (0x4C000,) if tot else (0x10000, 0x18000)     # the CVSD board switches the program's bank too
for s in starts:
    snd[s:s + len(code)] = code
    t = s + (0x4000 if tot else 0x8000)
    for v, a in ((-10, firq), (-8, cmd), (-4, cmd), (-2, org)):
        snd[t + v:t + v + 2] = a.to_bytes(2, 'big')
head = bytes([0x59, 0x55, 0]) + bytes(13)
open(out + '0', 'wb').write((b'' if tot else head) + bytes(prog) + rnd.randbytes(0x10000))
open(out + '1', 'wb').write(bytes(snd))
oki = bytearray(rnd.randbytes(0x2000 if tot else 2))    # sample 1 of bank 3; the other banks are empty
if tot:
    oki[0:16] = bytes(8) + bytes([0, 4, 0, 0, 0x1F, 0xFF, 0, 0])
open(out + '2', 'wb').write(bytes(oki))
print('smashtv_prog: %s, %d bytes of 6809 program' % (sys.argv[2], len(code)))
