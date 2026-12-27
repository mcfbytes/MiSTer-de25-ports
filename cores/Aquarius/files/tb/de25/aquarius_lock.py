#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For aquarius_lock.sh: writes OUT/up and OUT/de25, the VHDL that differs from de25/rtl: a random Z80 program of our own as the 8 KB
# ROM in upstream's and in the DE25's text, and upstream's Pla1.vhd and char_rom.vhd. The program writes the screen and every RAM
# range, reads the cartridge's, uses every port and never leaves its own code. OUT/screen has another one, which does nothing but write
# the screen, for the `rdw` arm: nearly every CPU cycle can meet the beam. No machine ROM is read.
# usage: aquarius_lock.py OUT SEED
import os
import random
import re
import sys

O, R = sys.argv[1], random.Random(int(sys.argv[2]))
W = lambda x: [x & 255, x >> 8]
B = lambda: R.randrange(256)
r8 = [0, 1, 2, 3, 7]                                        # B C D E A


def adr(write=False):
    k = R.random()
    lo, hi = ((0x3000, 0x37F0) if k < .5 else (0x3800, 0x3FE0) if k < .65 else (0x4000, 0x4FF0) if k < .8 else (0x5000, 0x7FF0) if k < .9 or write else
              (0x8000, 0xBFF0) if k < .95 else (0xC000, 0xFFF0))
    return R.randrange(lo, hi)


def simple():
    k, r, s = R.randrange(9), R.choice(r8), R.randrange(8)
    return ([0x80 | R.randrange(8) << 3 | s] if k < 3 else [0x40 | r << 3 | s] if k == 3 else [0x06 | r << 3, B()] if k == 4 else
            [0x04 | r << 3 | R.randrange(2)] if k == 5 else [0xCB, B() & 0xF8 | r] if k == 6 else
            [R.choice([0x27, 0x2F, 0x37, 0x3F, 0x07, 0x0F, 0x17, 0x1F, 0x08, 0xEB, 0xD9])] if k == 7 else [0xED, R.choice([0x44, 0x67, 0x6F, 0x5F])])


def psg():
    reg = R.choice([0, 1, 2, 3, 4, 5, 6, 7, 7, 8, 8, 9, 10, 11, 12, 13])
    v = R.choice([0x38, 0x30, 0x07, 0x00]) if reg == 7 else R.choice([15, 12, 16]) if reg in (8, 9, 10) else B() if reg % 2 == 0 or reg > 6 else 0
    return [0x3E, reg, 0xD3, 0xF7, 0x3E, v, 0xD3, 0xF6]


def block():
    k = R.random()
    if k < .10: return psg()
    if k < .16: return [0x3E, B(), 0xD3, R.choice([0xFF, 0xFC, 0xFC, 0xFE])]
    if k < .22: return [0x3E, B(), 0xDB, R.choice([0xFF, 0xFD, 0xFC]), 0x32] + W(adr(True))
    if k < .27: return [0x3E, R.choice([14, 15, 14, 15, R.randrange(16)]), 0xD3, 0xF7, 0xDB, 0xF6, 0x32] + W(adr(True))
    if k < .31: return [0x01, 0xFF, (~(1 << R.randrange(8))) & 255, 0xED, 0x40 | R.choice([2, 3, 7]) << 3, 0x21] + W(adr(True)) + [0x72]
    if k < .37: return [0x21] + W(adr()) + [0x11] + W(adr(True)) + [0x01] + W(R.randrange(1, 9)) + [0xED, R.choice([0xB0, 0xB8])]
    if k < .41: return [0x21] + W(adr()) + [0x01, 0xFC, R.randrange(1, 4), 0xED, R.choice([0xB3, 0xBB, 0xA3])]
    if k < .47: return [0xDD, 0x21] + W(adr(True)) + [0xDD, 0x70 | R.choice(r8), R.randrange(16), 0xDD, 0x86, R.randrange(16)]
    if k < .52: return [0x31] + W(0x3FF0) + [0xF5, 0xC5] + simple() + [0xD1, 0xF1]
    if k < .58:
        s = simple()
        return [R.choice([0x18, 0x20, 0x28, 0x30, 0x38]), len(s)] + s
    if k < .72: return [0x3A] + W(adr()) + [0x32] + W(adr(True))
    return [0x21] + W(adr()) + [x for _ in range(R.randrange(1, 6)) for x in simple()] + [0x21] + W(adr(True)) + [0x70 | R.choice(r8)]


rom = [0xF3, 0x31] + W(0x3FF0) + [0x3E, 7, 0xD3, 0xF7, 0x3E, 0x38, 0xD3, 0xF6, 0x3E, 8, 0xD3, 0xF7, 0x3E, 15, 0xD3, 0xF6]
start = len(rom)
while len(rom) < 0x1FE0: rom += block()
rom += [0xC3] + W(start)
rom += [0] * (0x2000 - len(rom))
# white on black everywhere first: a wrong character in a cell of one colour would not show
scr = [0xF3, 0x21] + W(0x3400) + [0x36, 0x70, 0x11] + W(0x3401) + [0x01] + W(0x3FF) + [0xED, 0xB0, 0x3E, 1]
start = len(scr)
while len(scr) < 0x1FE0: scr += [0x21] + W(R.choice([0x3000, 0x3000, 0x3000, 0x3400]) + R.randrange(1000)) + ([0x77] * 7 + [0x3C]) * R.randrange(2, 5)
scr += [0xC3] + W(start)
scr += [0] * (0x2000 - len(scr))
read = lambda p: open(p, encoding='latin1', newline='').read()


def put(d, name, text):
    os.makedirs('%s/%s' % (O, d), exist_ok=True)
    open('%s/%s/%s_a5.vhd' % (O, d, name), 'w', encoding='latin1', newline='').write(text)


for d, src, code in (('up', 'rtl/main_rom.vhd', rom), ('de25', 'de25/rtl/main_rom_a5.vhd', rom), ('screen', 'de25/rtl/main_rom_a5.vhd', scr)):
    it = iter(code)
    t, n = re.subn(r'X"[0-9A-Fa-f]{2}"', lambda m: 'X"%02X"' % next(it), read(src))
    if n != 0x2000: sys.exit('aquarius_lock: FAIL %d bytes in %s' % (n, src))
    put(d, 'main_rom', t)
# GHDL makes no netlist of `wait until (clk = '1')`: the same as rising_edge, still on the gated clock (aquarius_pla1.sh runs the unedited text)
t = read('rtl/Pla1.vhd')
for a, b in ((r"process begin(\s+)wait until \(clk = '1'\);", r"process(CLK) begin\1if rising_edge(CLK) then"), (r'end if;(\s+)end process;', r'end if; end if;\1end process;')):
    t, n = re.subn(a, b, t)
    if n != 1: sys.exit('aquarius_lock: FAIL Pla1.vhd is not the text this script knows')
put('up', 'Pla1', t)
put('up', 'char_rom', read('rtl/char_rom.vhd'))
