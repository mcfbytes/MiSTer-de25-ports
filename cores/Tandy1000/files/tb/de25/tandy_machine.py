#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The test program of tb/de25/tandy_machine.sh, assembled by hand: 8088 code of our own, no BIOS. It tests main memory, the
# A000 block, EMS and video memory, takes timer interrupts, plays all four sound sources and draws text and 16-colour pictures.
# Each round it writes its error count to port 378h. usage: python3 -I tb/de25/tandy_machine.py OUT.hex   (lines: ADDRESS WORD)
import random, sys
code, labels, fixes = bytearray(), {}, []
r = random.Random(1000)


def b(*v): code.extend(x & 255 for x in v)
def w(v): b(v, v >> 8)
def L(n): labels[n] = len(code)
def short(op, n): b(op, 0); fixes.append((len(code) - 1, n, 1))
def near(op, n): b(op, 0, 0); fixes.append((len(code) - 2, n, 2))
def ax(v): b(0xB8); w(v)
def outb(port, v):                              # mov dx,port; mov al,v; out dx,al   (BP keeps the error count)
    b(0xBA); w(port); b(0xB0, v, 0xEE)
def inb(port): b(0xBA); w(port); b(0xEC)
def es(v): ax(v); b(0x8E, 0xC0)
def crtc(t):
    for i, v in enumerate(t): outb(0x3D4, i); outb(0x3D5, v)
def gate(i, v): outb(0x3DA, i); outb(0x3DE, v)
def opl(i, v): outb(0x388, i); outb(0x389, v); b(0xB9); w(40); b(0xE2, 0xFE)       # the chip wants 23 us: mov cx,40; loop
def cms(i, v): outb(0x221, i); outb(0x220, v)
def test(seg): es(seg); near(0xE8, 'memtest')


b(0xFA, 0xFC)                                   # cli; cld
outb(0xA0, 0x08)                                # the 128 KB video window at 80000h, NMI off
ax(0); b(0x8E, 0xD8, 0x8E, 0xD0, 0xBC); w(0x7000)               # ds = ss = 0, sp = 7000h
b(0x31, 0xED)                                   # xor bp,bp
b(0xC7, 0x06); w(0x500); w(0)                   # round
b(0xC7, 0x06); w(0x502); w(0)                   # timer interrupts
b(0xC7, 0x06); w(0x20); fixes.append((len(code), 'int8', 0)); w(0)
b(0xC7, 0x06); w(0x22); w(0xF000)
b(0xC7, 0x06); w(0x3C); fixes.append((len(code), 'int15', 0)); w(0)      # the 8259's answer when the timer's request has gone
b(0xC7, 0x06); w(0x3E); w(0xF000)
for p, v in ((0x20, 0x13), (0x21, 0x08), (0x21, 0x09), (0x21, 0xFE), (0x43, 0x36), (0x40, 0x00), (0x40, 0x04),
             (0x43, 0xB6), (0x42, 0x80), (0x42, 0x02), (0x63, 0x99), (0x61, 0x03)): outb(p, v)
# OPL2: wave select on, one voice of two operators, the second a half sine
for i, v in ((1, 0x20), (0x20, 0x21), (0x23, 0x21), (0x40, 0x10), (0x43, 0), (0x60, 0xF0), (0x63, 0xF0), (0x80, 0x07),
             (0x83, 0x07), (0xE0, 1), (0xE3, 2), (0xA0, 0x98), (0xB0, 0x35)): opl(i, v)
for i, v in ((0x1C, 2), (0x1C, 1), (0, 0xFF), (1, 0x8F), (8, 0x40), (9, 0x90), (0x10, 0x44), (0x14, 3), (0x15, 0)): cms(i, v)
outb(0x3D8, 0x29); outb(0x3D9, 0x30); gate(3, 0)
crtc((113, 80, 90, 10, 31, 6, 25, 28, 2, 7, 6, 7, 0, 0))
b(0xFB)                                         # sti

L('round')
b(0x8B, 0x1E); w(0x500)                         # mov bx,[500h]
b(0xD1, 0xE3, 0xD1, 0xE3, 0x81, 0xC3); w(0x3A7) # shl bx,1 twice; add bx,3A7h: this round's seed
for s in (0x0800, 0x3123, 0x7000, 0xA000): test(s)
# EMS: four pages by the round's number, each behind its own quarter of the frame at C000h
for q in range(4):
    b(0xA0); w(0x500); b(0x24, 0x0F, 0x04, q * 16, 0xBA); w(0x260 + q); b(0xEE)     # al = [500h] & 15 + 16 q; out
    inb(0x260 + q)
for q in range(4): test(0xC000 + q * 0x400)
# page 0's frame again, now over the third quarter: the same data must be there
b(0xA0); w(0x500); b(0x24, 0x0F, 0xBA); w(0x262); b(0xEE)
b(0x1E, 0xB8); w(0xC800); b(0x8E, 0xD8, 0xBE); w(0); b(0xB9); w(24); b(0xFC, 0xF3, 0xAD, 0x1F)  # rep lodsw from C800h
for s in (0x8000, 0x9100): test(s)              # video memory through its window
# four notes on the Tandy chip: each access waits for its READY
for v in (0x80 | r.randrange(16), r.randrange(8, 48), 0x92, 0xA5, 0x12, 0xB4, 0xE4, 0xF6): outb(0xC0, v)
# a screen of changing characters and colours, then registers with nothing but a value to read
es(0xB800); b(0x31, 0xFF, 0xB9); w(400)         # xor di,di; mov cx,400
L('fill'); b(0x89, 0xD8, 0xAB); near(0xE8, 'next'); short(0xE2, 'fill')
outb(0x2FB, 0x80); outb(0x2F8, 1); outb(0x2F9, 0); outb(0x2FB, 3); outb(0x2FC, 0x10); outb(0x2F8, 0x5A)
b(0xB9); w(40); b(0xBA); w(0x2FD); L('poll'); b(0xEC); short(0xE2, 'poll'); inb(0x2F8)
for p in (0x201, 0x3F4, 0x3FD, 0x3DA, 0x61, 0x62, 0x21): inb(p)
for i in (0x0A, 0x0B, 0x0D, 0x20): outb(0x2C0, i); inb(0x2C1)
# four rounds of eight 320x200 in 16 colours with a new palette, else text
b(0xF6, 0x06); w(0x500); b(4, 0x75, 3); near(0xE9, 'text')
outb(0x3D8, 0x0B); gate(3, 0x10)
for i in range(16): gate(16 + i, r.randrange(16))
crtc((113, 80, 90, 10, 63, 6, 50, 56, 2, 3)); near(0xE9, 'shown')
L('text')
outb(0x3D8, 0x29); gate(3, 0)
crtc((113, 80, 90, 10, 31, 6, 25, 28, 2, 7))
L('shown')
b(0x89, 0xE8, 0xBA); w(0x378); b(0xEE)          # mov ax,bp; mov dx,378h; out dx,al
b(0xFF, 0x06); w(0x500); near(0xE9, 'round')

L('next')                                       # bx = 5 bx + 1234h
b(0x89, 0xD8, 0xD1, 0xE3, 0xD1, 0xE3, 0x01, 0xC3, 0x81, 0xC3); w(0x1234); b(0xC3)
L('memtest')                                    # 24 words at es:0 from seed bx, read back, errors counted in bp
b(0x53, 0x31, 0xFF, 0xB9); w(24)
L('m1'); b(0x89, 0xD8, 0xAB); near(0xE8, 'next'); short(0xE2, 'm1')
b(0x5B, 0x31, 0xFF, 0xB9); w(24)
L('m2'); b(0x26, 0x8B, 0x05, 0x39, 0xD8); short(0x74, 'm3'); b(0x45); L('m3')      # mov ax,es:[di]; cmp ax,bx; inc bp
b(0x47, 0x47); near(0xE8, 'next'); short(0xE2, 'm2'); b(0xC3)
L('int8')
b(0x50, 0x1E, 0x31, 0xC0, 0x8E, 0xD8, 0xFF, 0x06); w(0x502); b(0xB0, 0x20, 0xE6, 0x20, 0x1F, 0x58)
L('int15'); b(0xCF)

for at, n, size in fixes:
    v = labels[n] if size == 0 else labels[n] - at - size
    if size == 1:
        assert -128 <= v < 128, n
        code[at] = v & 255
    else:
        code[at:at + 2] = bytes((v & 255, v >> 8 & 255))
code += bytes(len(code) & 1)
rom = [(i, code[i] | code[i + 1] << 8) for i in range(0, len(code), 2)]
rom += [(0xFFF0, 0x00EA), (0xFFF2, 0x0000), (0xFFF4, 0x00F0)]     # the reset vector: jmp F000:0000
open(sys.argv[1], 'w').write(''.join('%04x %04x\n' % x for x in rom))
print('program: %d bytes' % len(code))
