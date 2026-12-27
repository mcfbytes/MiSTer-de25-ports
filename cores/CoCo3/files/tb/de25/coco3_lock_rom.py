#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A 32 KB ROM of our own for tb/de25/coco3_lock.sh: a random 6809 program, as $readmemh text.
usage: coco3_lock_rom.py SEED > rom.hex
Straight-line blocks that load, store and compute at random, and that write the GIME, PIA, SAM, palette, drive and SDC
registers; now and then a whole sector is read or written as DISK BASIC does. The stack, the ROM's pages and the program
are never remapped, so that it runs on whatever the registers hold. The interrupt handlers clear their sources."""
import random
import sys

r = random.Random(int(sys.argv[1]))
rom = bytearray(r.randrange(256) for _ in range(32768))
pc = 0x8000
def emit(*b):
    global pc
    for x in b:
        rom[pc - 0x8000] = x & 255
        pc += 1
def w(a): return (a >> 8) & 255, a & 255
def lda(v): emit(0x86, v)
def sta(a): emit(0xB7, *w(a))
def poke(a, v): lda(v); sta(a)
def ram(): return r.randrange(0x0100, 0x7B00)       # below the stack
def low(): return r.choice((ram(), r.randrange(0x0400, 0x0600)))

def handler(irq):       # clears the GIME's and the PIAs' flags, counts in RAM
    a = pc
    if not irq: emit(0x34, 0x02)                    # PSHS A: a FIRQ saves only PC and CC
    for reg in (0xFF93 if not irq else 0xFF92, 0xFF00, 0xFF02, 0xFF20, 0xFF22): emit(0xB6, *w(reg))
    emit(0x7C, *w(0x0080 + irq))
    if not irq: emit(0x35, 0x02)
    emit(0x3B)
    return a

emit(0x7E, 0, 0)
firq, irq = handler(0), handler(1)
nmi = pc; emit(0x7C, *w(0x0082)); emit(0x3B)
start = pc
rom[1:3] = bytes(w(start))
emit(0x1A, 0x50)                                    # interrupts off
for i in range(16): poke(0xFFA0 + i, 0x38 + i % 8)
poke(0xFF90, 0x4E); sta(0xFFDE)
emit(0x10, 0xCE, *w(0x7F00))                        # LDS: arms the NMI
for i in range(16): poke(0xFFB0 + i, r.randrange(64))
for a in (0xFF01, 0xFF03, 0xFF21, 0xFF23): poke(a, 0)
poke(0xFF00, 0); poke(0xFF02, 0xFF); poke(0xFF20, 0xFE); poke(0xFF22, 0xF8)
for a in (0xFF01, 0xFF03, 0xFF21, 0xFF23): poke(a, 0x34 + r.randrange(2))
poke(0xFF23, 0x3C); emit(0x1C, 0xAF)
loop = pc                                           # interrupts on

def alu():
    k = r.randrange(16)
    if k == 0: lda(r.randrange(256)); emit(0xC6, r.randrange(256))
    elif k == 1: emit(0xCC, r.randrange(256), r.randrange(256))
    elif k == 2: emit(r.choice((0x8B, 0x88, 0x84, 0x8A, 0x80, 0x89, 0x82, 0x81)), r.randrange(256))
    elif k == 3: emit(r.choice((0xCB, 0xC8, 0xC4, 0xCA, 0xC0, 0xC9, 0xC2, 0xC1)), r.randrange(256))
    elif k == 4: emit(r.choice((0x49, 0x59, 0x46, 0x56, 0x48, 0x58, 0x47, 0x57, 0x43, 0x53, 0x40, 0x50, 0x4C, 0x5A, 0x4D)))
    elif k == 5: emit(0x3D)                         # MUL
    elif k == 6: emit(r.choice((0x19, 0x1D, 0x12)))
    elif k == 7: emit(r.choice((0x1E, 0x1F)), r.choice((0x89, 0x98, 0x12, 0x21, 0x01, 0x10, 0x03)))
    elif k in (8, 9): emit(r.choice((0xB7, 0xF7, 0xFD, 0xBF, 0xFF)), *w(low()))
    elif k in (10, 11): emit(r.choice((0xB6, 0xF6, 0xFC, 0xBE, 0xFE, 0xBB, 0xF3, 0xB8, 0xB1)), *w(low()))
    elif k == 12: emit(r.choice((0x7C, 0x7A, 0x73, 0x70, 0x7F, 0x78, 0x74, 0x79, 0x76, 0x7D)), *w(low()))
    elif k == 13:                                   # indexed, both ways
        emit(0x8E, *w(ram())); emit(0xA6, 0x80); emit(0xE7, 0x80); emit(0xEC, r.randrange(16)); emit(0xED, 0x81)
    elif k == 14:
        emit(0x34, 0x7E if r.randrange(2) else 0x16); emit(0x35, 0x16)
        if rom[pc - 3 - 0x8000] == 0x7E: emit(0x35, 0x68)
    else:
        emit(r.choice((0x26, 0x27, 0x25, 0x2A, 0x2D, 0x2E, 0x22)), 3); emit(0x7C, *w(low()))

def regs():
    k = r.randrange(26)
    if k < 3: poke(r.choice((0xFF98, 0xFF99)), r.randrange(256))
    elif k == 3: poke(r.choice((0xFF9A, 0xFF9B, 0xFF9C)), r.randrange(64))
    elif k == 4: poke(r.choice((0xFF9D, 0xFF9E, 0xFF9F)), r.randrange(256))
    elif k < 9: poke(0xFFB0 + r.randrange(16), r.randrange(256))
    elif k == 9: poke(0xFF90, (r.randrange(256) & 0xB4) | 0x4A)
    elif k == 10: poke(0xFF91, r.choice((0, 0x20, 1, 0x21)))
    elif k == 11: poke(r.choice((0xFF92, 0xFF93)), r.randrange(64))
    elif k == 12: poke(0xFF95, r.randrange(256)); poke(0xFF94, r.randrange(1, 16))
    elif k == 13: poke(r.choice((0xFFA0, 0xFFA1, 0xFFA2, 0xFFA8, 0xFFA9, 0xFFAA)), r.choice([p for p in range(256) if p != 0x3B]))
    elif k < 16: sta(0xFFC0 + r.randrange(0x16))    # SAM: VDG mode and page
    elif k == 16: sta(0xFFD8 + r.randrange(2))      # speed
    elif k == 17: poke(0xFF22, r.randrange(256))
    elif k == 18:                                   # the sound's converter
        poke(0xFF23, 0x3C)
        for _ in range(8): poke(0xFF20, r.randrange(256))
    elif k == 19: poke(r.choice((0xFF01, 0xFF03, 0xFF21, 0xFF23)), r.choice((0x34, 0x3C, 0x3C)) | r.randrange(4))
    elif k == 20: poke(0xFF02, r.randrange(256)); emit(0xB6, *w(0xFF00)); sta(ram())
    elif k == 21: emit(0x1C, r.choice((0xEF, 0xBF, 0xAF)))  # interrupts on
    elif k == 22:                                   # the font, by its own registers
        poke(0xFFF0, r.choice((0xA5, 0x5A))); poke(0xFFF2, r.randrange(128))
        for _ in range(4): poke(0xFFF1, r.randrange(256))
        emit(0x12, 0x12); poke(0xFFF0, r.choice((0, 0xC3)))
    elif k == 23 and r.randrange(4) == 0: poke(0xFF7E, r.randrange(256))    # the 256-colour table
    else: emit(0xB6, *w(r.choice((0xFF00, 0xFF02, 0xFF20, 0xFF22, 0xFF8F, 0xFF90, 0xFF91, 0xFF92, 0xFF93, 0xFF98, 0xFF9D,
                                 0xFF7F, 0xFFA1, 0xFFB3, 0xFF69, 0xFFC6)))); sta(ram())

def busy(reg, bit, turns=0x0600):                   # waits, but not for ever
    emit(0x10, 0x8E, *w(turns)); a = pc
    emit(0x31, 0x3F); emit(0x27, 7); emit(0xB6, *w(reg)); emit(0x85, bit); emit(0x26, a - (pc + 2))

def sector(write):
    poke(0xFF7F, 0x33)
    sel = 0x28 | r.choice((1, 2, 4, 0x40))
    poke(0xFF40, sel); poke(0xFF49, 0); poke(0xFF4B, r.randrange(20))
    poke(0xFF48, 0x13); emit(0x12, 0x12, 0x12, 0x12, 0x12, 0x12); busy(0xFF48, 1)       # SEEK
    poke(0xFF4A, r.randrange(1, 19)); emit(0x8E, *w(r.randrange(0x4000, 0x7000))); emit(0x5F)
    poke(0xFF48, 0xA0 if write else 0x80); poke(0xFF40, sel | 0x80)
    a = pc
    if write: emit(0xA6, 0x80); emit(0xB7, *w(0xFF4B))
    else: emit(0xB6, *w(0xFF4B)); emit(0xA7, 0x80)
    emit(0x5A); emit(0x26, a - (pc + 2))
    busy(0xFF48, 1); sta(ram()); poke(0xFF40, 0)

def sdc(write):
    poke(0xFF7F, 0x11); poke(0xFF40, 0x43)
    for i in range(3): poke(0xFF49 + i, [0, 0, r.randrange(256)][i])
    poke(0xFF48, (0xA0 if write else 0x80) | r.randrange(2)); busy(0xFF48, 1)
    emit(0x8E, *w(r.randrange(0x4000, 0x7000))); emit(0xC6, 128); a = pc
    if write: emit(0xA6, 0x80); emit(0xB7, *w(0xFF4A)); emit(0xA6, 0x80); emit(0xB7, *w(0xFF4B))
    else: emit(0xB6, *w(0xFF4A)); emit(0xA7, 0x80); emit(0xB6, *w(0xFF4B)); emit(0xA7, 0x80)
    emit(0x5A); emit(0x26, a - (pc + 2))
    busy(0xFF48, 1); sta(ram()); poke(0xFF40, 0)

n = 0
while pc < 0xFD00:
    n += 1
    if n % 90 == 0: r.choice((sector, sdc))(r.randrange(2))
    elif r.randrange(5) == 0: regs()
    else: alu()
emit(0x7E, *w(loop))
for i, v in enumerate((0x8000, firq, firq, firq, irq, nmi, nmi, start)): rom[0x7FF0 + 2 * i:0x7FF2 + 2 * i] = bytes(w(v))
print('\n'.join('%02x' % b for b in rom))
