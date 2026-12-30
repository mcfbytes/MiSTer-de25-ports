#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Made-up ROM sets for the whole-core bench: small programs for each CPU of the board and noise for the graphics.
usage: mcr3_prog.py KIND OUTFILE    KIND: mcr3, journey, sg, tcs, scroll. Writes the download image of index 0, a byte a line.
The Z80 of the CPU board, the Z80 of the SSIO sound board, the 68000 of Sounds Good and Cheap Squeak Deluxe, the 6809 of
Turbo Cheap Squeak. With OUTFILE.wav for journey: a 16-bit WAV of made-up samples, 64-bit words for the DDR."""
import random
import struct
import sys


class Code:
    """Bytes with labels; `big` for the 68000 and the 6809."""
    def __init__(self, org=0, big=False):
        self.b, self.org, self.labels, self.fix, self.big = bytearray(), org, {}, [], big

    def pc(self):
        return self.org + len(self.b)

    def e(self, *x):
        self.b.extend(v & 0xFF for v in x)

    def w(self, v):
        if isinstance(v, str):
            self.fix.append((len(self.b), v, 'abs'))
            v = 0
        self.b.extend((v & 0xFFFF).to_bytes(2, 'big' if self.big else 'little'))

    def rel(self, op, n):
        """an 8-bit branch: opcode byte, then the distance from behind it"""
        self.e(op)
        self.fix.append((len(self.b), n, 'rel'))
        self.e(0)

    def label(self, n):
        self.labels[n] = self.pc()

    def to(self, a, v=0):
        assert self.pc() <= a
        self.b.extend(bytes([v]) * (a - self.pc()))

    def done(self):
        for at, n, k in self.fix:
            if k == 'abs':
                self.b[at:at + 2] = self.labels[n].to_bytes(2, 'big' if self.big else 'little')
            else:
                d = self.labels[n] - (self.org + at + 1)
                assert -128 <= d < 128 and d != 0, (n, d)
                self.b[at] = d & 0xFF
        return bytes(self.b)


class Z80(Code):
    def ld_a(self, n): self.e(0x3E, n)
    def out(self, p): self.e(0xD3, p)
    def in_(self, p): self.e(0xDB, p)
    def sta(self, a): self.e(0x32); self.w(a)
    def lda(self, a): self.e(0x3A); self.w(a)
    def ld_hl(self, n): self.e(0x21); self.w(n)
    def ld_bc(self, n): self.e(0x01); self.w(n)
    def ld_sp(self, n): self.e(0x31); self.w(n)
    def jp(self, a): self.e(0xC3); self.w(a)

    def fill(self, at, n, mul, add):
        """n bytes from `at`: low byte of the address times mul plus add."""
        self.ld_hl(at)
        self.ld_bc(n)
        top = self.pc()
        self.e(0x7D)                 # ld a,l
        for _ in range(mul - 1):
            self.e(0x85)             # add a,l
        self.e(0xC6, add, 0x77, 0x23, 0x0B, 0x78, 0xB1, 0xC2)    # add a,add; ld (hl),a; inc hl; dec bc; ld a,b; or c; jp nz
        self.w(top)


MAPS = {  # work RAM, sprites (512), palette (bytes), video RAMs (address, length)
    'mcr3':    (0xE000, 0xE800, (0xF800, 127), ((0xF000, 2048),)),
    'journey': (0xC000, 0xE000, (0xFF80, 127), ((0xE800, 2048),)),
    'sg':      (0xE000, 0xE800, (0xEC00, 128), ((0xF000, 2048),)),
    'tcs':     (0xE000, 0xE800, (0xEC00, 128), ((0xF000, 2048),)),
    'scroll':  (0xF000, 0xF800, (0xFA00, 128), ((0xE000, 2048), (0xE800, 1024))),
}


def main_cpu(kind):
    ram, spr, pal, vid = MAPS[kind]
    c = Z80()
    c.e(0xF3)                        # di
    c.ld_sp(ram + 0x7F0)
    c.ld_a(0x02); c.e(0xED, 0x47)    # ld i,a
    c.e(0xED, 0x5E)                  # im 2
    c.ld_a(0x00); c.out(0xF0)        # the CTC's vector
    c.ld_a(0xD5); c.out(0xF3); c.ld_a(0x01); c.out(0xF3)     # channel 3: each trigger (line 493)
    c.ld_a(0x85); c.out(0xF0); c.ld_a(0x40); c.out(0xF0)     # channel 0: a timer
    c.fill(pal[0], pal[1], 3, 0x11)
    for a, n in vid:
        c.fill(a, n, 1, 0x00)
    c.fill(spr, 512, 3, 0x40)
    c.e(0xFB)                        # ei
    c.label('loop')
    for p, a in enumerate((0, 1, 2, 3, 4, 7)):
        c.in_(a); c.sta(ram + 0x10 + p)
    c.lda(ram); c.e(0x3C); c.sta(ram)                        # a counter
    if kind in ('mcr3', 'journey', 'scroll'):                # commands to the SSIO board
        c.out(0x1C); c.lda(ram + 0x10); c.out(0x1D); c.lda(ram + 0x11); c.out(0x1E); c.lda(ram); c.e(0xE6, 0x3F); c.out(0x1F)
    if kind == 'journey':
        c.e(0xF6, 0x01)              # or 1: the music plays
        c.out(0x04)
    elif kind in ('mcr3', 'scroll'):
        c.lda(ram); c.out(0x04)
        if kind == 'scroll':         # the lamps, the sound board, the inputs' select, and the picture's scroll
            c.out(0x84); c.lda(ram + 1); c.out(0x86); c.e(0xE6, 0x87); c.out(0x85)
    else:
        c.lda(ram); c.out(0x05)
        if kind == 'sg':
            c.e(0xF6, 0x60)          # or 60: Sounds Good stays out of its reset
        c.out(0x06)
    c.lda(ram + 0x20); c.sta(ram + 0x30)                     # what a save restored
    c.lda(ram + 0x400); c.sta(ram + 0x401)
    v = vid[0][0]
    c.lda(ram); c.ld_hl(ram + 0x100); c.e(0x85, 0x6F, 0x77)  # hl+=a; ld (hl),a
    c.e(0x7E); c.sta(v + 0x42)                               # read back to the screen
    c.lda(ram + 1); c.sta(v + 0x110)
    c.lda(ram); c.sta(spr + 4); c.sta(spr + 10)              # a sprite moves
    c.lda(spr + 4); c.sta(ram + 0x40); c.lda(v + 0x42); c.sta(ram + 0x41)
    c.lda(ram); c.e(0xE6, 0x0F); c.sta(pal[0] + 2); c.sta(pal[0] + 0x13)
    c.ld_hl(0x1000); c.lda(ram); c.e(0x6F, 0x7E); c.sta(ram + 0x42)     # a table in the ROM: ld l,a; ld a,(hl)
    c.ld_bc(0x0200)
    c.label('wait')
    c.e(0x0B, 0x78, 0xB1, 0xC2); c.w('wait')
    c.jp('loop')
    for n, cell in (('isr0', 2), ('isr1', 3), ('isr2', 4), ('isr3', 1)):
        c.label(n)
        c.e(0xF5, 0xE5)              # push af; push hl
        c.ld_hl(ram + cell); c.e(0x34)                       # inc (hl)
        if n == 'isr0':
            c.ld_a(0x01); c.out(0xF0); c.ld_a(0x85); c.out(0xF0); c.ld_a(0x80); c.out(0xF0)
        c.e(0xE1, 0xF1, 0xFB, 0xED, 0x4D)                    # pop; ei; reti
    c.to(0x200)
    for n in ('isr0', 'isr1', 'isr2', 'isr3'):
        c.w(n)
    return c.done()


def ssio_cpu():
    c = Z80()
    c.e(0xF3)
    c.ld_sp(0x83F0)
    c.jp('start')
    c.to(0x38)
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
    c.ld_hl(0x1000); c.lda(0x8200); c.e(0x6F, 0x7E); c.sta(0x8120)
    c.jp('loop')
    return c.done()


def m68k(pia, ram, table, tablen):
    """Sums a ROM table into the DAC; the main CPU's strobe interrupts through the PIA (level 4)."""
    c = Code(big=True)
    c.w(ram >> 16); c.w((ram & 0xFFFF) + 0xFF0)              # the stack
    c.w(0); c.w(0x400)                                       # the start
    c.to(0x70); c.w(0); c.w('irq')
    c.to(0x400)
    W = lambda *x: [c.w(v) for v in x]
    W(0x41F9, pia >> 16, pia & 0xFFFF)                       # lea PIA,a0: +0 port A, +2 port B, +4 control A, +6 control B
    W(0x43F9, ram >> 16, ram & 0xFFFF)                       # lea RAM,a1
    W(0x10BC, 0x00FF, 0x117C, 0x00F0, 0x0002)                # both directions
    W(0x117C, 0x0007, 0x0004, 0x117C, 0x0004, 0x0006)        # CA1 rising interrupts; the data registers
    W(0x4251, 0x4269, 0x0006, 0x7000)                        # clr.w (a1), 6(a1); moveq #0,d0
    W(0x46FC, 0x2000)                                        # interrupts on
    c.label('again')
    W(0x45F9, table >> 16, table & 0xFFFF)                   # lea table,a2
    c.label('loop')
    W(0x5240, 0x321A, 0xD240, 0x3281)                        # addq #1,d0; move (a2)+,d1; add d0,d1; move d1,(a1)
    W(0x10A9, 0x0001)                                        # move.b 1(a1),(a0): the DAC
    W(0x1141, 0x0002)                                        # move.b d1,2(a0): its low bits and the status
    W(0x1428, 0x0002, 0x1342, 0x0004)                        # port B: the main CPU's command, to the RAM
    W(0xD529, 0x0003)                                        # add.b d2,3(a1)
    W(0xB5FC, (table + tablen) >> 16, (table + tablen) & 0xFFFF)     # cmpa.l #end,a2
    c.rel(0x66, 'loop')
    c.rel(0x60, 'again')
    c.label('irq')
    W(0x1610, 0x5269, 0x0006, 0x4E73)                        # move.b (a0),d3 clears it; addq #1,6(a1); rte
    return c.done()


def m6809():
    c = Code(0x8000, big=True)
    c.e(0x1A, 0x50, 0x10, 0xCE); c.w(0x1FF0)                 # orcc #50; lds
    for v, a in ((0xFF, 0x4000), (0xF0, 0x4001), (0x07, 0x4002), (0x04, 0x4003)):
        c.e(0x86, v, 0xB7); c.w(a)                           # lda #v; sta a
    c.e(0x7F); c.w(0x0010); c.e(0x7F); c.w(0x0011)           # clr
    c.e(0x1C, 0xEF)                                          # andcc: interrupts on
    c.label('again')
    c.e(0x8E); c.w(0x9000)                                   # ldx #table
    c.label('loop')
    c.e(0xA6, 0x80, 0xBB); c.w(0x0010)                       # lda ,x+; adda 10
    c.e(0xB7); c.w(0x4000); c.e(0xB7); c.w(0x0020)           # sta: the DAC, the RAM
    c.e(0xF6); c.w(0x4001); c.e(0xF7); c.w(0x0021)           # port B: the command
    c.e(0xF7); c.w(0x4001); c.e(0x7C); c.w(0x0010)           # stb; inc 10
    c.e(0x8C); c.w(0xA000)
    c.rel(0x26, 'loop')
    c.rel(0x20, 'again')
    c.label('irq')
    c.e(0xB6); c.w(0x4000); c.e(0x7C); c.w(0x0011); c.e(0x3B)    # lda port A clears it; inc 11; rti
    c.to(0xFFF8, 0x12)
    for n in ('irq', 0x8000, 0x8000, 0x8000):
        c.w(n)
    return c.done()


def put(rom, at, code):
    rom[at:at + len(code)] = code


kind, out = sys.argv[1:3]
size = {'mcr3': 0x3A000, 'journey': 0x3A000, 'sg': 0x68000 + 0x10000, 'tcs': 0x48000, 'scroll': 0x41000}[kind]
rom = bytearray(random.Random(1).randbytes(size))
put(rom, 0, main_cpu(kind))
if kind in ('mcr3', 'journey', 'scroll'):
    put(rom, 0xE000, ssio_cpu())
if kind == 'scroll':                                         # two halves: odd bytes, then even ones
    p = m68k(0x18000, 0x1C000, 0x1000, 0x800)
    put(rom, 0x10000, p[1::2])
    put(rom, 0x14000, p[0::2])
if kind == 'sg':
    p = m68k(0x60000, 0x70000, 0x4000, 0x4000)
    put(rom, 0x60000, p[1::2])
    put(rom, 0x70000, p[0::2])
if kind == 'tcs':
    put(rom, 0x40000, m6809())
with open(out, 'w') as f:
    f.write(''.join('%02x\n' % v for v in rom))
if kind == 'journey':
    n = 4096
    s = random.Random(3)
    data = b''.join(struct.pack('<h', s.randrange(-20000, 20000)) for _ in range(n))
    w = b'RIFF' + struct.pack('<I', 36 + len(data)) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, 1, 1, 44100, 88200, 2, 16) + b'data' + struct.pack('<I', len(data)) + data
    w += bytes(-len(w) % 8 + 16)
    with open(out + '.wav', 'w') as f:
        f.write(''.join('%016x\n' % v for v in struct.unpack('<%dQ' % (len(w) // 8), w)))
print('%d' % size)
