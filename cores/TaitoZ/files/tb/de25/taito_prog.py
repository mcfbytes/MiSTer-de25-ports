#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The 68000 program of tb/de25/taitoz_emu.sh (S.C.I.'s address map): palette, tile RAM, sprite RAM, work RAM, ROM reads
and the vblank interrupt. usage: taito_prog.py OUT.hex"""
import sys
w = [0] * 4096
w[0], w[1], w[2], w[3] = 0x0010, 0x7000, 0x0000, 0x0400
for v in range(2, 256):
    w[2 * v], w[2 * v + 1] = 0x0000, 0x0300
w[0x180] = 0x4E73                                   # 0x300: RTE
p = []
def lea(reg, a): p.extend([0x41F9 | reg << 9, a >> 16, a & 0xFFFF])
def fill(reg, a, n):
    lea(reg, a)
    p.extend([0x323C, n - 1, 0x30C0 | reg << 9, 0x5E40, 0x51C9, 0xFFFA])   # D1=n-1; loop: MOVE.W D0,(An)+; ADDQ.W #7,D0; DBRA D1
p.extend([0x303C, 0x1234])
p.extend([0x33FC, 0x0001, 0x0040, 0x0000])          # MOVE.W #1,$400000: releases the sub CPU (it runs this program too)
# palette: TC0110PCR's address and data registers
lea(0, 0x800000)
p.extend([0x323C, 255, 0x3081, 0x3140, 0x0002, 0x5E40, 0x51C9, 0xFFF6])
p.extend([0x46FC, 0x2000])                          # interrupts on
top = len(p)
fill(1, 0xA00000, 0x2000)
# sprite RAM: every word 0x0042, so the sprite chips have a list
lea(2, 0xC00000)
p.extend([0x3C3C, 0x0042, 0x323C, 0x0FFF, 0x34C6, 0x51C9, 0xFFFC])
lea(3, 0x100000)
p.extend([0x3680, 0x3813, 0x3684, 0x3A39, 0x0000, 0x0402, 0xDA53, 0x3685])
p.extend([0x6000, ((top - len(p) - 1) * 2) & 0xFFFF])
w[0x200:0x200 + len(p)] = p
open(sys.argv[1], 'w').write(''.join('%04x\n' % x for x in w))
