#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Made-up ROMs for narc_emu.sh: a TMS34010 program that uses every device of the game board, a 6809 program that uses every
# device of the sound board on both CPUs, noise for the rest. usage: narc_prog.py OUT_PREFIX SEED   writes OUT_PREFIX0, 1, 3
import random
import sys

out, rnd = sys.argv[1], random.Random(int(sys.argv[2]))
BASE = 0xFFC00000
prog = bytearray(rnd.randbytes(0x80000))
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
def pixst(s, p): w(0xF800 | s << 5 | p)                 # PIXT Rs,*Rd
def pixld(p, d): w(0xFA00 | p << 5 | d)                 # PIXT *Rs,Rd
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
movi(0x01800000, 3), movi(4096, 4)                    # the palette, two entries at a time
k = pc
rand(), stp(0, 3, 1), dsj(4, k)
movi(0x001FE000, 3), movi(256, 4)                     # lines 510 and 511, the source of the erased lines
k = pc
rand(), stp(0, 3, 1), dsj(4, k)
for reg, v in ((9, 0xFFFC), (8, 0x8010), (10, 150), (5, 26), (6, 426), (0x1B, 0), (0x15, 8)):
    movi(v, 1), st(1, 0xC0000000 + reg * 16)          # DPYSTRT, DPYCTL, DPYINT, VEBLNK, VSBLNK, DPYTAP, PSIZE
movi(0x0402, 1), st(1, 0xC0000110), w(0x0D60)         # INTENB: display and blitter; EINT
movi(0xFB00, 1), st(1, 0x01E00000), movi(500, 4)      # the sound board's reset line
k = pc
dsj(4, k)
movi(0xFFFF, 1), st(1, 0x01E00000)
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
for a in (0x01C00000, 0x01C00010, 0x01C00020, 0x01C00030, 0x01C00060, 0x01A80040, 0xC00001C0, 0xC00001D0):
    ld(a, 4), add(4, SUM)
rand(), mov(0, 1), andi(0x0F00, 1), st(1, 0x01C00060)
ptr(0x01800000, 0xFFE0, 3), ldi(3, 4, 1), add(4, SUM), rand(), sti(0, 3, 1)
rand(), mov(0, 1), andi(0x3FF, 1), addi(0xFC00, 1), st(1, 0x01E00000), movi(300, 4)     # a command with either strobe, both or none
k = pc
dsj(4, k)
movi(0xFFFF, 1), st(1, 0x01E00000)
movi(0x8810, 1), st(1, 0xC0000080)                    # the shift register: two rows copied, whole groups and then word by word
for mask in (0x1FE000, 0x1FFFF8):
    ptr(0, mask, 3), pixld(3, 4), add(4, SUM), ptr(0, mask, 3), pixst(0, 3)
movi(0x8010, 1), st(1, 0xC0000080)
st(SUM, 0x01080040, 1)
rand(), mov(0, 1), andi(0x3F0, 1), xor(6, 1), andi(0xFFF0, 1), addi(0xC, 1), st(1, 0xC0000090)   # the picture scrolls
jr(0, loop)
isr = pc                                # the display interrupt, B0 only
ld(0x01080020, B), w(0x1000 | 1 << 5 | B), st(B, 0x01080020), lng(0x09E0 | B, 0), st(B, 0xC0000120), w(0x0940)
blt = pc                                # the blitter's: a write to its command ends the request
ld(0x01080060, B), w(0x1000 | 1 << 5 | B), st(B, 0x01080060), lng(0x09E0 | B, 0), st(B, 0x01A00000), w(0x0940)
if pc > 0x8000:
    sys.exit('narc_prog: the program is too long')
for vec, to in ((0xFFFFFFE0, 0), (0xFFFFFEA0, isr), (0xFFFFFFC0, blt)):
    pc = (vec - BASE) // 16
    w(addr(to), addr(to) >> 16)

# ---- the two 6809s
class Cpu:
    def __init__(self, org): self.org, self.code = org, bytearray()
    def o(self, h, v=None): self.code.extend(bytes.fromhex(h) + (b'' if v is None else (v & 0xFFFF).to_bytes(2, 'big')))
    def here(self): return self.org + len(self.code)
    def back(self, op, to): self.o(op + '%02X' % ((to - self.here() - 2) & 255))


YM = 0x2000
m = Cpu(0xC000)
o, here, back = m.o, m.here, m.back


def ymw(r, v):                          # one register of the YM2151, after its busy flag
    k = here()
    o('B6', YM + 1), back('2B', k)
    o('86%02X' % r), o('B7', YM), o('86%02X' % v), o('12'), o('12'), o('B7', YM + 1)


def work(ram):                          # a byte of the banked ROM, both halves of the RAM
    o('7C', 0x0010), o('F6', 0x0010), o('8E', 0x4000), o('3A'), o('F6', 0x0011), o('3A'), o('A684'), o('BB', 0x0011), o('B7', 0x0011)
    for a in ram:
        o('8E', a), o('F6', 0x0010), o('3A'), o('A784'), o('E684'), o('FB', 0x0013), o('F7', 0x0013)


o('1A50'), o('10CE', 0x1FF0), o('4F'), o('1F8B')
for a in range(0x10, 0x20):
    o('B7', a)
for r, v in ((0x20, 0xC7), (0x28, 0x4C), (0x40, 0x01), (0x60, 0x08), (0x68, 0x10), (0x70, 0x08), (0x78, 0x00), (0x80, 0x1F), (0x88, 0x1F),
             (0x90, 0x1F), (0x98, 0x1F), (0xE0, 0x0F), (0xE8, 0x0F), (0xF0, 0x0F), (0xF8, 0x0F), (0x08, 0x78), (0x10, 0xF0), (0x14, 0x15)):
    ymw(r, v)
o('1CAF')
main = here()
work((0x0100, 0x1100))
o('F6', 0x0010), o('C41F'), o('8E', 0xCE00), o('3A'), o('A784'), o('E684'), o('FB', 0x0013), o('F7', 0x0013)      # the hidden RAM in the ROM's window
o('B6', 0x0011), o('B7', 0x3000), o('B7', 0x2800), o('B7', 0x2C00), o('B7', 0x3800)                            # DAC, talkback, the slave's command, the bank
o('F6', 0x0010), o('2603'), o('B7', 0x3C00), o('BD', 0xE000), o('7E', main)
firq = here()                           # the YM2151's timer, about every 1 ms
o('3402'), o('7C', 0x0015), o('8614'), o('B7', YM), o('8615'), o('12'), o('12'), o('B7', YM + 1), o('3502'), o('3B')
irq = here()
o('B6', 0x3400), o('B7', 0x0012), o('7C', 0x0016), o('3B')
nmi = here()
o('B6', 0x3400), o('B7', 0x0012), o('7C', 0x0017), o('3B')

s = Cpu(0xC000)
o, here = s.o, s.here
o('1A50'), o('10CE', 0x1FF0), o('4F'), o('1F8B')
for a in range(0x10, 0x20):
    o('B7', a)
o('1CAF')
smain = here()
work((0x0100, 0x1100))
o('B6', 0x0011), o('B7', 0x3000), o('B7', 0x2400), o('B7', 0x2000), o('B7', 0x3800), o('44'), o('B7', 0x2400), o('B7', 0x2000)     # DAC, two bits of CVSD, the bank
o('BD', 0xE000), o('7E', smain)
sfirq = here()
o('3402'), o('B6', 0x3400), o('B7', 0x0012), o('7C', 0x0015), o('3502'), o('3B')
snd = bytearray(rnd.randbytes(0x120000))
for base, c, vec in ((0, m, (firq, irq, irq, nmi, 0xC000)), (0x90000, s, (sfirq, sfirq, sfirq, sfirq, 0xC000))):
    if len(c.code) > 0xD00:
        sys.exit('narc_prog: a 6809 program is too long')
    top = base + 0x8C000
    snd[top:top + len(c.code)] = c.code
    snd[top + 0x2000:top + 0x2004] = bytes((0x7C, 0x00, 0x14, 0x39))     # INC $14, RTS: code that comes through the SDRAM's cache
    for a, v in zip((0xFFF6, 0xFFF8, 0xFFFA, 0xFFFC, 0xFFFE), vec):
        snd[top + a - 0xC000:top + a - 0xBFFE] = v.to_bytes(2, 'big')
open(out + '0', 'wb').write(b'NZ' + bytes(14) + bytes(prog) + rnd.randbytes(0x10000))
open(out + '1', 'wb').write(bytes(snd))
open(out + '3', 'wb').write(rnd.randbytes(0x8000))
print('narc_prog: %d and %d bytes of 6809 program' % (len(m.code), len(s.code)))
