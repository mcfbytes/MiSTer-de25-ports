#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80 program of tb/de25/ep_machine.sh, in place of the system ROM (none of Enterprise's code is in it). Written by a small
# assembler as $readmemh text, 128 KB. It reports by OUT (70h): values that do not depend on how long anything took.
# usage: python3 -I tb/de25/ep_machine.py > rom.hex
import random, sys

rom, L, fix = bytearray(0x20000), {}, []
used = set()
pc = 0


def b(*v):
    global pc
    for x in v:
        if pc in used: sys.exit('ep_machine.py: %04X written twice' % pc)
        used.add(pc); rom[pc] = x & 255; pc += 1


def lab(n): L[n] = pc
def w(op, n):                                   # opcode bytes and a 16-bit address or label
    b(*(op if isinstance(op, tuple) else (op,)))
    if isinstance(n, str): fix.append((pc, n, 2)); n = 0
    b(n, n >> 8)
def jr(op, n): b(op); fix.append((pc, n, 1)); b(0)
def ld_a(v): b(0x3E, v)
def out(p, v=None):
    if v is not None: ld_a(v)
    b(0xD3, p)
def inp(p): b(0xDB, p)
def call(n): w(0xCD, n)
def jp(n): w(0xC3, n)
def rep(v=None): out(0x70, v)
def jnz(n): jr(0x20, n)
def jz(n): jr(0x28, n)
def push_all(): b(0xF5)


b(0xF3); jp('start')
pc = 0x38                                       # IM 1: count, remember the flags, acknowledge both sources
b(0xF5); w(0x3A, 'cnt'); b(0x3C); w(0x32, 'cnt'); inp(0xB4); w(0x32, 'last'); w(0x3A, 'ack'); b(0xD3, 0xB4); b(0xF1, 0xFB, 0xED, 0x4D)
L['cnt'], L['last'], L['ack'] = 0x4000, 0x4001, 0x4002

pc = 0x100
lab('start'); out(0xB1, 0xF8); w(0x31, 0x7FF0); out(0xB3, 0xFC)
# ---- RAM: four segments written, then read
SEG = (0xC0, 0xD3, 0xEA, 0xF7)
for s in SEG: out(0xB2, s); w(0x21, 0x8000); ld_a(s); call('fill')
for s in SEG: out(0xB2, s); w(0x21, 0x8000); call('sum')
# ---- the ROM's copy, every segment; segment 7 is RAM from 2000h up and not below
for s in range(1, 8): out(0xB2, s); w(0x21, 0x8000 + 0x111 * s); call('sum')
w(0x21, 0xA000); ld_a(0x5A); call('fill'); w(0x21, 0xA000); call('sum')
w(0x21, 0x9000); ld_a(0xA5); call('fill'); w(0x21, 0x9000); call('sum')
# ---- the picture: the line table, 8 KB of data, Nick's registers
w(0x21, 'lpt'); w(0x11, 0xC000); w(0x01, 0x100); b(0xED, 0xB0)
w(0x21, 0xC100); ld_a(0x37)
for _ in range(16): call('fill')
out(0x80, 0x15); out(0x81, 0x6B); out(0x82, 0); out(0x83, 0); out(0x83, 0x40); out(0x83, 0xC0)
# ---- Dave
snd = (0x20, 0x01, 0x35, 0x40, 0x11, 0x80, 0x8B, 0x00, 0x3F, 0x20, 0x11, 0x3F, 0x09, 0x3F, 0x22, 0x18)
for i, v in enumerate(snd): out(0xA0 + i, v)
# ---- keyboard, joystick and the tape bits
for r in range(10): out(0xB5, r); inp(0xB5); rep(); inp(0xB6); rep()
# ---- the SD card behind segment 7
out(0xB2, 7); ld_a(0); w(0x32, 0xBC01); w(0x32, 0xBC03)
b(0x06, 10); lab('sd0'); ld_a(0xFF); call('xch'); jr(0x10, 'sd0')
ld_a(0x80); w(0x32, 0xBC01)
w(0x21, 'cmd0'); call('cmd'); rep()
w(0x21, 'cmd8'); call('cmd'); rep(); call('four')
lab('acmd'); w(0x21, 'cmd55'); call('cmd'); w(0x21, 'cmd41'); call('cmd'); b(0xB7); jnz('acmd'); rep()
w(0x21, 'cmd58'); call('cmd'); rep(); call('four')
w(0x21, 'rd5'); call('block')
w(0x21, 'wr9'); call('cmd'); rep(); ld_a(0xFF); call('xch'); ld_a(0xFE); call('xch')
w(0x01, 0x200); b(0x1E, 0x77)
lab('sdw'); b(0x7B); call('prng'); b(0x5F); call('xch'); b(0x0B, 0x78, 0xB1); jnz('sdw')
ld_a(1); call('xch'); ld_a(2); call('xch')
lab('sdr'); ld_a(0xFF); call('xch'); b(0xFE, 0xFF); jz('sdr'); b(0xE6, 0x1F); rep()
lab('sdb'); ld_a(0xFF); call('xch'); b(0xFE, 0xFF); jnz('sdb')
w(0x21, 'rd9'); call('block'); w(0x21, 'rd5'); call('block')
ld_a(0); w(0x32, 0xBC01)
# ---- the floppy: restore, seek 40, read, write, read back, side 1
out(0x18, 0x41); out(0x18, 0x01); inp(0x18); b(0xE6, 0x7D); rep()
out(0x10, 0x08); call('busy'); out(0x13, 40); out(0x10, 0x18); call('busy'); b(0xE6, 0xFD); rep()   # not the index pulse
inp(0x11); rep()
def rdsec(s): out(0x12, s); out(0x10, 0x88); call('frd')
rdsec(3); rdsec(9)
out(0x12, 4); out(0x10, 0xA8); call('fwr'); rdsec(4)
out(0x18, 0x11); rdsec(4); rdsec(12)            # side 1; a sector that is not there
# ---- interrupts: three of the line table's, then five of Dave's 1 kHz
def ints(en, ack, n):
    b(0xAF); w(0x32, 'cnt'); ld_a(ack); w(0x32, 'ack'); out(0xB4, ack); b(0xED, 0x56, 0xFB)
    k = 'w%X' % pc
    lab(k); w(0x3A, 'cnt'); b(0xFE, n); jr(0x38, k)
    b(0xF3); out(0xB4, 0); w(0x3A, 'cnt'); rep(); w(0x3A, 'last'); b(0xE6, en); rep()
ints(0x20, 0x30, 3); ints(0x02, 0x03, 5)
rep(0xE0)
lab('stop'); jr(0x18, 'stop')

# ---- subroutines
lab('prng'); b(0xC5, 0x47, 0x87, 0x87, 0x80, 0xC6, 17, 0xC1, 0xC9)      # A = 5 A + 17
lab('fill'); w(0x01, 0x200)                                             # 512 bytes at HL from A
lab('fil1'); b(0xF5); call('prng'); b(0xAD, 0xAC, 0x77, 0xF1); call('prng'); b(0x23, 0x5F, 0x0B, 0x78, 0xB1, 0x7B); jnz('fil1'); b(0xC9)
lab('sum'); w(0x01, 0x200); w(0x11, 0)                                  # reports a rotating sum of 512 bytes
lab('sum1'); b(0x7B, 0x07, 0x86, 0x5F, 0x8A, 0x57, 0x23, 0x0B, 0x78, 0xB1); jnz('sum1'); b(0x7B); rep(); b(0x7A); rep(); b(0xC9)
lab('xch'); w(0x32, 0xBC00); b(0xE3, 0xE3, 0xE3, 0xE3); w(0x3A, 0xBC00); b(0xC9)
lab('cmd'); ld_a(0xFF); call('xch'); b(0x06, 6)
lab('cmd1'); b(0x7E, 0x23); call('xch'); jr(0x10, 'cmd1')
lab('cmd2'); ld_a(0xFF); call('xch'); b(0xCB, 0x7F); jnz('cmd2'); b(0xC9)
lab('four'); b(0x06, 4); lab('four1'); ld_a(0xFF); call('xch'); rep(); jr(0x10, 'four1'); b(0xC9)
lab('block'); call('cmd'); rep()                                        # a block's sum
lab('blk1'); ld_a(0xFF); call('xch'); b(0xFE, 0xFE); jnz('blk1')
w(0x01, 0x200); w(0x11, 0)
lab('blk2'); ld_a(0xFF); call('xch'); b(0x67, 0x7B, 0x07, 0x84, 0x5F, 0x8A, 0x57, 0x0B, 0x78, 0xB1); jnz('blk2')
b(0x7B); rep(); b(0x7A); rep(); ld_a(0xFF); call('xch'); ld_a(0xFF); call('xch'); b(0xC9)
lab('busy'); b(0x06, 40); lab('bus0'); jr(0x10, 'bus0'); lab('bus1'); inp(0x10); b(0xCB, 0x47); jnz('bus1'); b(0xC9)
def xfer(name, io):                             # until INTRQ (bit 1 of 18h); a byte at DRQ (bit 7); then the count, the sum, the status
    lab(name); w(0x01, 0); w(0x11, 0); w(0x21, 0); b(0x06, 40); lab(name + '0'); jr(0x10, name + '0')
    lab(name + '1'); inp(0x18); b(0xCB, 0x7F); jz(name + '2'); io()
    b(0x67, 0x7B, 0x07, 0x84, 0x5F, 0x8A, 0x57, 0x03); jr(0x18, name + '1')
    lab(name + '2'); b(0xCB, 0x4F); jz(name + '1'); b(0x78); rep(); b(0x79); rep(); b(0x7B); rep(); b(0x7A); rep(); inp(0x10); b(0xE6, 0x7F); rep(); b(0xC9)
xfer('frd', lambda: inp(0x13))
xfer('fwr', lambda: (b(0x79), call('prng'), b(0xD3, 0x13)))
for n, v in (('cmd0', (0x40, 0, 0, 0, 0, 0x95)), ('cmd8', (0x48, 0, 0, 1, 0xAA, 0x87)), ('cmd55', (0x77, 0, 0, 0, 0, 1)),
             ('cmd41', (0x69, 0x40, 0, 0, 0, 1)), ('cmd58', (0x7A, 0, 0, 0, 0, 1)), ('rd5', (0x51, 0, 0, 0, 5, 1)),
             ('wr9', (0x58, 0, 0, 0, 9, 1)), ('rd9', (0x51, 0, 0, 0, 9, 1))): lab(n); b(*v)
# the line table: lines, mode, margins, two data addresses, eight colours; every video mode; the video interrupt; sync; reload
def lpb(lines, mode, colour, vres=0, lm=11, rm=51, ld1=0x100, ld2=0x900, vint=0, rel=0, alt=0):
    b(256 - lines, rel | mode << 1 | vres << 4 | colour << 5 | vint << 7, lm | (alt & 3) << 6, rm | (alt >> 2) << 6,
      ld1, ld1 >> 8, ld2, ld2 >> 8, 0x00, 0xFF, 0x49, 0x92, 0x24, 0xE3, 0x1C, 0x57)
pc = 0xF00; lab('lpt')
lpb(150, 1, 0); lpb(30, 1, 1, vres=1, ld1=0x300); lpb(30, 7, 2, ld1=0x500); lpb(20, 7, 3, ld1=0x700); lpb(40, 2, 0, ld2=0xA00)
lpb(24, 3, 0, ld2=0x8, alt=12); lpb(24, 4, 1, ld2=0x4, alt=4); lpb(24, 5, 0, ld2=0x3); lpb(10, 1, 0, lm=20, rm=40, alt=3, vint=1)
lpb(22, 0, 0, lm=63, rm=0); lpb(4, 0, 0, lm=6, rm=63); lpb(4, 0, 0, lm=63, rm=0); lpb(40, 0, 0, lm=63, rm=0, rel=1)
if pc > 0x1000: sys.exit('ep_machine.py: the line table is too long')

for at, n, size in fix:
    v = L[n]
    if size == 2: rom[at], rom[at + 1] = v & 255, v >> 8
    else:
        d = v - at - 1
        if not -128 <= d <= 127: sys.exit('ep_machine.py: %s is too far from %04X' % (n, at))
        rom[at] = d & 255
random.seed(11)
for i in range(0x4000, 0x20000): rom[i] = random.randrange(256)
print('\n'.join('%02x' % x for x in rom))
