#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes the test ROM of tb/de25/vb_console.sh (16 KB, one 16-bit word a line) and prints where it halts.
usage: vb_console_rom.py OUT.hex PASSES WORDS   The program is this file's own; nothing comes from a game."""
import sys

out, passes, words = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
TABLE, STEP, FIRST = 0x1000, 0x9E37, 0x1234
code, labels, fix = [], {}, []


def i5(op, imm, r2): code.append(op << 10 | r2 << 5 | imm & 31)
def rr(op, r1, r2): code.append(op << 10 | r2 << 5 | r1)
def i16(op, imm, r1, r2): code.extend((op << 10 | r2 << 5 | r1, imm & 0xFFFF))
def br(cond, label): fix.append((len(code), cond, label)); code.append(0)
def at(label): labels[label] = len(code)


MOVEA, ADDI, ANDI, MOVHI, LDB, LDH, LDW, STB, STH, STW = 0x28, 0x29, 0x2D, 0x2F, 0x30, 0x31, 0x33, 0x34, 0x35, 0x37
CMP, XOR, ADDS, MOVS, BNE, BR, HALT, LDSR = 0x03, 0x0E, 0x11, 0x10, 0b1010, 0b0101, 0x1A, 0x1C
i16(MOVHI, 0x0200, 0, 10)            # r10 the hardware registers
i5(MOVS, 1, 2); i16(STB, 0x24, 10, 2)     # WCR: one wait for the ROM
i5(MOVS, passes, 20)
at('pass')
i16(MOVHI, 0x0600, 0, 11); i16(MOVHI, 0x0500, 0, 12)
i16(MOVHI, 0x0700, 0, 13); i16(MOVEA, TABLE, 13, 13)
i16(MOVEA, FIRST, 0, 6); i16(MOVEA, words, 0, 14)
at('word')                           # a table word, a byte through the cartridge RAM, a word through the work RAM
i16(LDH, 0, 13, 5); i16(ANDI, 0xFFFF, 5, 5); rr(CMP, 6, 5); br(BNE, 'bad')
i16(STB, 0, 11, 5); i16(LDB, 0, 11, 7); rr(XOR, 5, 7); i16(ANDI, 0xFF, 7, 7); br(BNE, 'bad')
i16(STW, 0, 12, 6); i16(LDW, 0, 12, 8); rr(CMP, 6, 8); br(BNE, 'bad')
i16(MOVEA, STEP, 6, 6); i16(ANDI, 0xFFFF, 6, 6)
i5(ADDS, 2, 13); i5(ADDS, 2, 11); i5(ADDS, 4, 12); i5(ADDS, -1, 14); br(BNE, 'word')
i16(MOVHI, 0x0600, 0, 11); i16(MOVEA, 0x4000, 11, 11); i16(MOVEA, 64, 0, 14); i16(MOVEA, 7, 0, 9)
at('burst')                          # writes as fast as the CPU can, then all of them read back
i16(STB, 0, 11, 9); i5(ADDS, 2, 11); i5(ADDS, 3, 9); i5(ADDS, -1, 14); br(BNE, 'burst')
i16(MOVHI, 0x0600, 0, 11); i16(MOVEA, 0x4000, 11, 11); i16(MOVEA, 64, 0, 14); i16(MOVEA, 7, 0, 9)
at('check')
i16(LDB, 0, 11, 7); rr(XOR, 9, 7); i16(ANDI, 0xFF, 7, 7); br(BNE, 'bad')
i5(ADDS, 2, 11); i5(ADDS, 3, 9); i5(ADDS, -1, 14); br(BNE, 'check')
i5(MOVS, 2, 2); i5(LDSR, 24, 2)      # CHCW: the instruction cache on from the second pass
i5(ADDS, -1, 20); br(BNE, 'pass')
br(BR, 'good')
code.extend([0] * 8)
at('good'); code.append(HALT << 10); code.extend([0] * 15)
at('bad'); code.append(HALT << 10)
for n, cond, label in fix:
    d = 2 * (labels[label] - n)
    assert -256 <= d < 256, label
    code[n] = 0b100 << 13 | cond << 9 | d & 0x1FF
assert len(code) < TABLE // 2 and words <= 2048
rom = code + [0] * (0x2000 - len(code))
for k in range(words):
    rom[TABLE // 2 + k] = (FIRST + k * STEP) & 0xFFFF
rom[0x1FF8:0x1FFB] = [MOVHI << 10 | 1 << 5, 0x0700, 0x06 << 10 | 1]     # reset vector FFFFFFF0: jump to 07000000
open(out, 'w').write('\n'.join('%04x' % w for w in rom) + '\n')
print('%x %x' % (0x07000000 + 2 * labels['good'], 0x07000000 + 2 * labels['bad']))
