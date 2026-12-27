#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A 192 KB memory image of our own for atom_lock.sh: a random 6502 program that uses every device of the Atom, in both the
# Atom's and the BBC model's ROM area. usage: tb/de25/atom_lock_rom.py SEED OUT.hex
# With --avr OUT.vhd in place of these: rtl/AVR8/Memory/XPM_AtoMMC2.vhd with a random AVR program for the firmware.
import random
import re
import sys


def avr(out):
    r = random.Random(5)
    # reset to 0x80, every other vector returns; the registers of the ports, SPI, UART, timers and interrupt masks
    ios = [0x1B, 0x1A, 0x18, 0x17, 0x15, 0x14, 0x12, 0x11, 0x0D, 0x0E, 0x0F, 0x0C, 0x0A, 0x09, 0x03, 0x02, 0x33, 0x32, 0x31, 0x37, 0x39]
    p = [0x940C, 0x0080] + [0x9518] * 126

    def ldi(d, k):
        p.append(0xE000 | (k & 0xF0) << 4 | (d - 16) << 4 | k & 15)

    def port(a, d, write):
        p.append((0xB800 if write else 0xB000) | (a & 0x30) << 5 | d << 4 | a & 15)

    ldi(16, 0xFF), port(0x3D, 16, 1), ldi(16, 0x0F), port(0x3E, 16, 1), ldi(27, 2)
    for a in (0x17, 0x11):                                  # DDRB, DDRD: the lines to the Atom and the card are outputs
        ldi(16, 0xFF), port(a, 16, 1)
    p.append(0x9478)                                        # SEI
    while len(p) < 9000:
        k, d, e = r.random(), r.randrange(16, 26), r.randrange(16, 26)
        if k < .2:
            ldi(d, r.randrange(256))
        elif k < .4:                                        # any register but the two directions
            port(r.choice([a for a in ios if a not in (0x17, 0x11)]), d, 1)
        elif k < .52:                                       # an answer for the 6502: PORTA, then the write strobe PB1 down and up
            port(0x1B, d, 1)
            p.extend([0x9800 | 0x18 << 3 | 1, 0x9A00 | 0x18 << 3 | 1])
        elif k < .66:
            port(r.choice((0x19, 0x16, 0x10, 0x0F, 0x0E, 0x0B, 0x01, 0x32)), d, 0)
        elif k < .86:                                       # ADD ADC SUB EOR AND OR
            p.append(r.choice((0x0C00, 0x1C00, 0x1800, 0x2400, 0x2000, 0x2800)) | (e & 16) << 5 | d << 4 | e & 15)
        elif k < .94:                                       # ST X+ and LD X; PUSH and POP
            p.extend(r.choice(([0x920D | d << 4], [0x900C | d << 4], [0x920F | d << 4, 0x900F | e << 4])))
        elif k < .96:
            ldi(27, r.randrange(1, 11))
        else:
            p.append((0x9A00 if r.random() < .5 else 0x9800) | r.choice((0x18, 0x12)) << 3 | r.randrange(8))
    p.extend([0x940C, 0x0080])
    p.extend([0x9518] * (10240 - len(p)))
    it = iter(p)
    t, n = re.subn(r'x"[0-9A-Fa-f]{4}"', lambda m: 'x"%04X"' % next(it), open('rtl/AVR8/Memory/XPM_AtoMMC2.vhd', encoding='latin-1').read())
    assert n == 10240, n
    open(out, 'w', encoding='latin-1').write(t)


if sys.argv[1] == '--avr':
    avr(sys.argv[2])
    sys.exit()
r = random.Random(int(sys.argv[1]))
mem = bytearray(r.randrange(256) for _ in range(196608))
code, BASE, END = bytearray(), 0xC000, 0xFE00


def w(*b):
    code.extend(b)


def a16(op, a):
    w(op, a & 255, a >> 8)


def video():
    return r.choice((0x8000 + r.randrange(0x200), 0x8000 + r.randrange(0x2000)))


def device():
    k = r.random()
    if k < .16:
        return 0xB000 + r.choice((0, 0, 1, 2, 2, 3))
    if k < .26:
        return 0xB400 + r.randrange(16)
    if k < .46:
        return r.choice((0xB800 + r.randrange(16), 0xBD00 + r.randrange(16)))
    if k < .72:
        return 0xBDC0 + r.randrange(32)
    if k < .96:
        return 0xBDE0 + r.randrange(32)
    return r.choice((0xBFFF, 0xB700, 0xBC00))


def store(a, v):
    w(0xA9, v)
    a16(0x8D, a)


def block():
    k = r.random()
    if k < .22:                                             # a device: write, read back into the running sum
        a = device()
        if r.random() < .7:
            store(a, r.choice((r.randrange(256), 0, 0xFF, 1 << r.randrange(8))))
        a16(0xAD, a)
        w(0x45, 0x40, 0x85, 0x40)
    elif k < .36:                                           # a byte written and read in the next instruction, RMW too
        a = r.choice((video(), r.randrange(0x200, 0x6000), 0xA000 + r.randrange(0x1000)))
        store(a, r.randrange(256))
        a16(r.choice((0xAD, 0xEE, 0x0E, 0xCD, 0x6D)), a)
        a16(0x4D, a)
        w(0x85, 0x41)
    elif k < .52:                                           # a run of video RAM, from the sum or a constant
        n, a = r.randrange(8, 256), 0x8000 + r.randrange(0x1F00)
        w(0xA2, n)
        v = r.choice((0x8A, 0xA5, 0x45))                    # TXA, LDA zp, EOR zp
        w(*((v,) if v == 0x8A else (v, 0x40)))
        a16(0x9D, a)
        w(0xCA, 0xD0, 256 - (7 if v == 0x8A else 8))        # DEX, BNE to the value
    elif k < .60:                                           # stack, zero page indirect
        w(0xA5, 0x40, 0x48, 0x08, 0xA9, r.randrange(256), 0x28, 0x68, 0x85, 0x42, 0xA9, r.randrange(0x02, 0x60), 0x85, 0x43,
          0xA0, r.randrange(256), 0x91, 0x42, 0x51, 0x42, 0x85, 0x40)
    elif k < .74:                                           # arithmetic
        for _ in range(r.randrange(1, 7)):
            w(r.choice((0x69, 0x29, 0x49, 0x09, 0xE9, 0xC9, 0xA9)), r.randrange(256), r.choice((0x0A, 0x2A, 0x4A, 0x6A, 0xAA, 0xE8, 0xC8, 0x18, 0x38, 0xB8)))
        w(0x85, 0x40)
    elif k < .80:                                           # a read of ROM or an undecoded place
        a16(0xAD, r.choice((r.randrange(0xC000, 0x10000), 0xA000 + r.randrange(0x1000), 0xB100 + r.randrange(0x200))))
        w(0x45, 0x40, 0x85, 0x40)
    elif k < .90:                                           # wait, so that the picture and the sound go on
        w(0xA0, r.randrange(1, 9), 0xA2, r.randrange(1, 255), 0xCA, 0xD0, 0xFD, 0x88, 0xD0, 0xF8)
    elif k < .94:
        w(r.choice((0x58, 0x78)))                           # CLI, SEI
    else:                                                   # a video mode with its voice: 8255, GODIL, SID
        store(0xB003, 0x8A)
        store(0xB000, r.randrange(16) << 4 | r.randrange(16))
        store(0xBDE0, r.choice((0, 0x10, 0x20, 0x30, 0x80, r.randrange(256))))
        store(0xBDD8, 15)
        for a in (0xBDC0, 0xBDC1, 0xBDC5, 0xBDC6):
            store(a, r.randrange(256) | 0x10)
        store(0xBDC4, r.choice((0x11, 0x21, 0x41, 0x81)))


w(0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA9, 0x00, 0x85, 0x40)     # SEI CLD LDX #FF TXS
start = BASE + len(code)
while len(code) < END - BASE - 200:
    block()
a16(0xEE, 0x0050)                                           # one round done
a16(0x4C, start)
irq = BASE + len(code)
w(0x48, 0xE6, 0x51)                                         # PHA, INC 51, clear and stop the VIA's interrupts
a16(0xAD, 0xB804)
w(0xA9, 0x7F)
a16(0x8D, 0xB80D)
a16(0x8D, 0xB80E)
w(0x68, 0x40)
assert len(code) <= END - BASE
for page in (0x00000, 0x20000):
    mem[page + BASE:page + BASE + len(code)] = code
    mem[page + 0xFFFA:page + 0x10000] = bytes([irq & 255, irq >> 8, BASE & 255, BASE >> 8, irq & 255, irq >> 8])
open(sys.argv[2], 'w').write(''.join('%02X\n' % b for b in mem))
