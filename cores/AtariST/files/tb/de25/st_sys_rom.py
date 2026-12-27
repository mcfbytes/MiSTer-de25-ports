#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The 68000 program st_sys.sh runs from the TOS address, assembled here (no Atari code).
usage: st_sys_rom.py OUT [mste] [plainst] [floppy] [hog]
It loops: RAM patterns as long words, words and bytes, a blitter copy, sound, the keyboard's ACIA, a timer, and with `floppy` a
sector through the DMA; $7F00 counts the loops, $7F04 the errors, $7F08 a running checksum of what the devices answered.
`hog` runs from RAM and does nothing but read RAM."""
import struct
import sys

opt = sys.argv[2:]
BASE = 0xE00000
w, lab, fix = [], {}, []


def L(name): lab[name] = len(w)
def E(*v): w.extend(x & 0xFFFF for x in v)
def A(a): return ((a >> 16) & 0xFFFF, a & 0xFFFF)
def movb(i, a): E(0x13FC, i, *A(a))
def movw(i, a): E(0x33FC, i, *A(a))
def lea(a, n): E(0x41F9 | n << 9, *A(a))
def ldl(i, n): E(0x203C | n << 9, *A(i))
def ldw(i, n): E(0x303C | n << 9, i)
def bra(op, to): E(op, 0); fix.append((len(w) - 1, to))       # word displacement: 6000 bra, 6600 bne, 6700 beq, 51C8+n dbra
def add(m, n): E(0xD080 | n << 9 | m)                          # add.l Dm,Dn
def eor(m, n): E(0xB180 | m << 9 | n)                          # eor.l Dm,Dn
def bne_err(ok): bra(0x6700, ok); E(0x5286); L(ok)             # beq ok; addq.l #1,d6


E(*A(0x7000), 0, 0)                                            # stack, start
L('start')
E(0x46FC, 0x2700)
movb(0x0A, 0xFFFF8001)
movb(0x01, 0xFFFF8201); movb(0x00, 0xFFFF8203); movb(0x02, 0xFFFF820A); movb(0x00, 0xFFFF8260)
for i in range(16): movw(i * 0x111, 0xFFFF8240 + 2 * i)
if 'mste' in opt: movb(0x03, 0xFFFF8E21)                       # 16 MHz and the cache's bus
E(0x7A00, 0x7C00, 0x7E00)                                      # d5 loops, d6 errors, d7 checksum
if 'hog' in opt:
    lea(0x20000, 0); lea(BASE + 2 * 0, 1); fix.append((len(w) - 2, '#hog'))
    ldw(259, 0); L('mv'); E(0x20D9); bra(0x51C8, 'mv')         # move.l (a1)+,(a0)+
    E(0x4EF9, *A(0x20000))
    L('hog'); lea(0x30000, 0); ldw(15, 1); L('h1')
    for _ in range(64): E(0x2018)                              # move.l (a0)+,d0
    bra(0x51C9, 'h1'); E(0x5285); E(0x23C5, *A(0x7F00)); bra(0x6000, 'hog')
    E(*[0x4E71] * 400)
movb(0x03, 0xFFFFFC00); movb(0x96, 0xFFFFFC00)                 # keyboard ACIA
movb(0x80, 0xFFFFFC02)
movb(0x40, 0xFFFFFA1F); movb(0x03, 0xFFFFFA19)                 # MFP timer A
if 'plainst' not in opt:                                       # a plain ST has no DMA sound: a bus error
    movb(0x02, 0xFFFF8903); movb(0x00, 0xFFFF8905); movb(0x00, 0xFFFF8907)   # DMA sound: 20000..21000, for ever
    movb(0x02, 0xFFFF890F); movb(0x10, 0xFFFF8911); movb(0x00, 0xFFFF8913)
    movb(0x81, 0xFFFF8921); movb(0x03, 0xFFFF8901)
movb(0x07, 0xFFFF8800); movb(0xFE, 0xFFFF8802); movb(0x08, 0xFFFF8800); movb(0x0F, 0xFFFF8802)
movb(0x00, 0xFFFF8800); movb(0x40, 0xFFFF8802)
if 'floppy' in opt:
    movb(0x0E, 0xFFFF8800); movb(0x04 | 0x01, 0xFFFF8802)      # port A: drive A, side 0
    L('fr0'); movw(0x0080, 0xFFFF8606); movw(0x0B, 0xFFFF8604)  # restore, no spin-up wait
    L('fr'); E(0x0839, 5, *A(0xFFFFFA01)); bra(0x6600, 'fr')
    E(0x3039, *A(0xFFFF8604)); E(0x0800, 4); bra(0x6600, 'fr0')    # RNF: the disk is not in yet; again, as TOS does
L('loop')
E(0x2005); ldl(0x9E3779B1, 1); E(0xC0C1); E(0x4640); add(1, 0)  # d0 = f(loop)
E(0x2400)                                                      # d2 = d0
lea(0x20000, 0); ldw(1023, 3)
L('f1'); E(0x20C2); E(0xE79A); add(1, 2); bra(0x51CB, 'f1')    # move.l d2,(a0)+; rol.l #3,d2; add.l d1,d2; dbra d3
E(0x2400); lea(0x20000, 0); ldw(1023, 3)
L('c1'); E(0xB498); bne_err('k1'); E(0xE79A); add(1, 2); bra(0x51CB, 'c1')
lea(0x24001, 0); E(0x3400); ldw(511, 3)                        # bytes at odd and even addresses
L('f2'); E(0x10C2); E(0x5242); bra(0x51CB, 'f2')               # move.b d2,(a0)+; addq.w #1,d2
lea(0x24001, 0); E(0x3400); ldw(511, 3)
L('c2'); E(0xB418); bne_err('k2'); E(0x5242); bra(0x51CB, 'c2')
if 'plainst' not in opt:                                        # a plain ST has none: its address is a bus error
    for r, v in ((0x20, 2), (0x22, 2), (0x24, 2), (0x26, 0), (0x28, 0xFFFF), (0x2A, 0xFFFF), (0x2C, 0xFFFF), (0x2E, 2), (0x30, 2),
                 (0x32, 3), (0x34, 0), (0x36, 128), (0x38, 4)): movw(v, 0xFFFF8A00 + r)
    movb(2, 0xFFFF8A3A); movb(3, 0xFFFF8A3B); movb(0, 0xFFFF8A3D); movb(0x80, 0xFFFF8A3C)
    L('bw'); E(0x0839, 7, *A(0xFFFF8A3C)); bra(0x6600, 'bw')
    lea(0x20000, 0); lea(0x30000, 1)
    E(0x7800)                                                      # d4 counts here: d3 is the data
    L('c3'); E(0x2618); E(0xB699); bne_err('k3'); E(0x5244); E(0x0C44, 256); bra(0x6600, 'c3')
E(0x4280); E(0x1039, *A(0xFFFFFC00)); E(0x4281); E(0x1239, *A(0xFFFFFC02)); add(0, 7); E(0xE79F); eor(1, 7)
E(0x1039, *A(0xFFFFFA1F)); add(0, 7); E(0xE79F); E(0x1039, *A(0xFFFF8209)); add(0, 7)
E(0x33C7, *A(0xFFFF8240))
if 'floppy' in opt:
    movb(0x00, 0xFFFF860D); movb(0x00, 0xFFFF860B); movb(0x04, 0xFFFF8609)
    movw(0x0190, 0xFFFF8606); movw(0x0090, 0xFFFF8606); movw(1, 0xFFFF8604)
    movw(0x0084, 0xFFFF8606); E(0x3005); E(0x0240, 7); E(0x5240); E(0x33C0, *A(0xFFFF8604))   # sector 1 + loop % 8
    movw(0x0080, 0xFFFF8606); movw(0x88, 0xFFFF8604)
    L('fl'); E(0x0839, 5, *A(0xFFFFFA01)); bra(0x6600, 'fl')
    E(0x4280); E(0x3039, *A(0xFFFF8604)); add(0, 7)
    lea(0x40000, 0); E(0x4281); E(0x4280); ldw(255, 3)
    L('s1'); E(0x3018); add(0, 1); bra(0x51CB, 's1')
    E(0x23C1, *A(0x7F0C))                                      # the sector's sum
    # write it back, one word changed, to sector 9
    E(0x33C5, *A(0x40000)); movb(0x00, 0xFFFF860D); movb(0x00, 0xFFFF860B); movb(0x04, 0xFFFF8609)
    movw(0x0090, 0xFFFF8606); movw(0x0190, 0xFFFF8606); movw(1, 0xFFFF8604)
    movw(0x0184, 0xFFFF8606); movw(9, 0xFFFF8604); movw(0x0180, 0xFFFF8606); movw(0xA8, 0xFFFF8604)
    L('fw'); E(0x0839, 5, *A(0xFFFFFA01)); bra(0x6600, 'fw')
    E(0x3039, *A(0xFFFF8604)); add(0, 7)
E(0x5285); E(0x23C6, *A(0x7F04)); E(0x23C7, *A(0x7F08)); E(0x23C5, *A(0x7F00))
bra(0x6000, 'loop')
for at, to in fix:
    if to == '#hog': w[at:at + 2] = A(BASE + 2 * lab['hog'])
    else: w[at] = (lab[to] - at) * 2 & 0xFFFF
w[2:4] = A(BASE + 2 * lab['start'])
w += [(i * 0x3D09 + 7) & 0xFFFF for i in range(8192 - len(w))]
open(sys.argv[1], 'wb').write(struct.pack('>%dH' % len(w), *w))
print('st_sys_rom: %d words, %s' % (max(lab.values()), ' '.join(opt) or 'plain'))
