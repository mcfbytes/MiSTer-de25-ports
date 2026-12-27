#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The program of tb/de25/pcjr_lock.sh in place of a BIOS: 64 KB at F0000, one hex byte a line. It sets seven video modes in
# turn, fills the picture memory, writes and reads back main memory, and uses the timer, interrupts, NMI, sound, serial
# ports, clock chip, floppy and joystick ports. At 0500: rounds, 0502: wrong read-backs, 0506: timer ticks, 0508: NMIs.
# usage: python3 -I pcjr_lock_prog.py OUT
import sys
code, labels, fix = bytearray(), {}, []
def b(*v): code.extend(x & 255 for x in v)
def w(v): b(v, v >> 8)
def at(n): labels[n] = len(code)
def abs16(n): fix.append((len(code), n, 0)); w(0)
def rel8(op, n): b(op); fix.append((len(code), n, 1)); b(0)
def rel16(op, n): b(op); fix.append((len(code), n, 2)); w(0)
def out8(p, v): b(0xB0, v, 0xE6, p)                               # mov al,v / out p,al
def outdx(p): b(0xBA); w(p); b(0xEE)                              # mov dx,p / out dx,al
def sum_in(p): b(0xBA); w(p); b(0xEC); b(0x00, 0x06); w(0x0504)   # mov dx,p / in al,dx / add [0504],al
def rnd(): rel16(0xE8, 'rnd')                                     # call: ax = bp = next random word

b(0xFA, 0xFC, 0x31, 0xC0, 0x8E, 0xD8, 0x8E, 0xD0, 0x8E, 0xC0, 0xBC); w(0x0700)
b(0x31, 0xFF, 0xB9); w(256)                                       # every vector to isr
at('ivt'); b(0xB8); abs16('isr'); b(0xAB, 0xB8); w(0xF000); b(0xAB); rel8(0xE2, 'ivt')
b(0xC7, 0x06); w(8); abs16('nmi')
b(0x31, 0xC0)
for v in range(0x500, 0x50C, 2): b(0xA3); w(v)
b(0xBD); w(0xA55A)
out8(0x20, 0x13); out8(0x21, 0x08); out8(0x21, 0x09); out8(0x21, 0x00)
out8(0x43, 0x36); out8(0x40, 0x00); out8(0x40, 0x08)
out8(0x43, 0xB6); out8(0x42, 0x23); out8(0x42, 0x01)
out8(0x61, 0x03); out8(0xA0, 0x80)
for base in (0x2F8, 0x3F8):                                       # 8N1, divisor 1
    for r, v in ((3, 0x83), (0, 1), (1, 0), (3, 3), (4, 3)): b(0xB0, v); outdx(base + r)
b(0xFB)
at('main'); b(0xBB); abs16('modes')
at('mode'); b(0x2E, 0x8B, 0x37, 0x09, 0xF6); rel8(0x75, 'go'); rel8(0xEB, 'main')      # mov si,cs:[bx] / or si,si
at('go'); b(0x43, 0x43, 0x53)                                     # inc bx, inc bx, push bx
at('set'); b(0x2E, 0xAD, 0x09, 0xC0); rel8(0x74, 'setdone')
b(0x89, 0xC2); rel8(0x78, 'doin')
b(0x2E, 0xAC, 0xEE); rel8(0xEB, 'set')
at('doin'); b(0x80, 0xE6, 0x7F, 0xEC); rel8(0xEB, 'set')          # and dh,7F / in al,dx
at('setdone')
b(0xB8); w(0xB800); b(0x8E, 0xC0, 0x31, 0xFF, 0xB9); w(300)
at('fill'); rnd(); b(0xAB); rel8(0xE2, 'fill')
b(0xB9); w(40)
at('ram'); rnd(); b(0x25); w(0x6FFF); b(0x05); w(0x2000); b(0x8E, 0xC0)                # es = 2000 to 8FFF
rnd(); b(0x89, 0xC7); rnd(); b(0x26, 0x89, 0x05); b(0x26, 0x8B, 0x1D, 0x39, 0xC3); rel8(0x74, 'same')
b(0xFF, 0x06); w(0x0502)
at('same'); b(0xF7, 0xE5, 0x01, 0x06); w(0x0504); rel8(0xE2, 'ram')                    # mul bp / add [0504],ax
b(0x1E, 0xB8); w(0xB800); b(0x8E, 0xD8, 0xB8); w(0x3000); b(0x8E, 0xC0, 0x31, 0xF6, 0x31, 0xFF, 0xB9); w(64)
b(0xF3, 0xA5, 0x1F)                                               # rep movsw, picture memory to 30000
for i in range(6): rnd(); b(0xE6, 0xC0)
b(0xB0, 0xFF); outdx(0x201)
rnd(); outdx(0x2F8); rnd(); outdx(0x3F8); rnd(); outdx(0x3D9)
rnd(); b(0x24, 0x0F); outdx(0x2C0)
for p in (0x40, 0x42, 0x61, 0x62, 0x60, 0x201, 0x3DA, 0x3D5, 0x2FD, 0x3FD, 0x2F8, 0x3F8, 0x2C1, 0xF4, 0x3DF, 0x201, 0x378): sum_in(p)
b(0xB9); w(1200); at('wait'); rel8(0xE2, 'wait'); sum_in(0x201)
b(0xFF, 0x06); w(0x0500); b(0x5B); rel16(0xE9, 'mode')
at('rnd'); b(0xD1, 0xE5); rel8(0x73, 'nox'); b(0x81, 0xF5); w(0x1021)                  # shl bp,1 / xor bp,1021
at('nox'); b(0x45, 0x89, 0xE8, 0xC3)
at('isr'); b(0x50, 0xB0, 0x20, 0xE6, 0x20, 0xFF, 0x06); w(0x0506); b(0x58, 0xCF)
at('nmi'); b(0x50, 0xE4, 0xA0, 0xFF, 0x06); w(0x0508); b(0x58, 0xCF)

# the modes of pcjr_video_tb.sv: {gate array 0, 3}, CRTC 0 to 9, page register
T80 = (113, 80, 90, 10, 8, 2, 5, 6, 2, 7); T40 = (56, 40, 44, 6, 8, 2, 5, 6, 2, 7)
G2 = (56, 40, 44, 6, 34, 2, 20, 28, 2, 1); G4 = (113, 80, 90, 10, 17, 2, 10, 13, 2, 3)
M = ((9, 2, T80, 0x3F), (8, 4, T40, 0x3F), (0x0A, 0, G2, 0x7F), (0x0A, 8, G2, 0x7F), (0x1A, 0, G2, 0x7F), (0x1B, 0, G4, 0xFF), (0x0B, 0, G4, 0xFF))
at('modes')
for i in range(len(M)): abs16('m%d' % i)
w(0)
for i, (g0, g3, t, page) in enumerate(M):
    at('m%d' % i)
    def gate(r, v): w(0x83DA); w(0x3DA); b(r); w(0x3DA); b(v)
    gate(0, g0); gate(1, 15); gate(2, i); gate(3, g3)
    for p in range(16): gate(16 + p, p)
    for r, v in enumerate(t): w(0x3D4); b(r); w(0x3D5); b(v)
    for r, v in ((10, 6), (11, 7), (12, 0), (13, 0), (14, 0), (15, 9 * i)): w(0x3D4); b(r); w(0x3D5); b(v)
    w(0x3DF); b(page); w(0x3D8); b(g0); w(0)
for p, n, kind in fix:
    d = labels[n] - (p + kind)
    if kind == 0: code[p:p + 2] = labels[n].to_bytes(2, 'little')
    elif kind == 1: assert -128 <= d <= 127, n; code[p] = d & 255
    else: code[p:p + 2] = (d & 0xFFFF).to_bytes(2, 'little')
rom = bytearray((i * 37 >> 3) & 255 for i in range(65536))
assert len(code) <= 4096     # what the bench loads
rom[:len(code)] = code
rom[0xFFF0:0xFFF5] = bytes((0xEA, 0, 0, 0, 0xF0))
open(sys.argv[1], 'w').write(''.join('%02x\n' % x for x in rom))
