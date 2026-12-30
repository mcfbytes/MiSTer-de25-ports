#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for airbustr_emu.sh: noise for the graphics and three small Z80 programs of our own. No game data.
usage: airbustr_prog.py OUTFILE SEED"""
import random
import sys

rnd = random.Random(int(sys.argv[2]))
img = bytearray(rnd.getrandbits(8) for _ in range(0x220000))
for t in range(0, 0x3000, 5):                 # some empty sprites and tiles, as in a game
    img[0xA0000 + 128 * t:0xA0000 + 128 * t + 128] = bytes(128)
base = pc = 0


def at(b, a):
    global base, pc
    base, pc = b, a


def o(code, *args):
    """hex opcode bytes, then (value, bytes) operands, low byte first"""
    global pc
    b = bytes.fromhex(code)
    for v, n in args:
        b += (v & (256 ** n - 1)).to_bytes(n, 'little')
    img[base + pc:base + pc + len(b)] = b
    pc += len(b)


def b1(v): return (v, 1)
def b2(v): return (v, 2)


def jr(code, to): o(code, b1(to - pc - 2))


def lcg(v):                                   # HL = 5 HL + c at v
    o('2A', b2(v)), o('54'), o('5D'), o('29'), o('29'), o('19'), o('11', b2(13849)), o('19'), o('22', b2(v))


def count(v, end):                            # an interrupt that counts
    o('F5'), o('E5'), o('2A', b2(v)), o('23'), o('22', b2(v)), o('E1'), o('F1')
    o(end)


# the sample chip's table: phrases 1 and 2, noise as samples
img[0x60008:0x6000E] = bytes((0, 0x10, 0, 3, 0xFF, 0xFF))
img[0x60010:0x60016] = bytes((1, 0x20, 0, 2, 0x7F, 0xFF))
# main CPU: interrupts by mode 2, vectors FF and FD
at(0, 0)
o('C3', b2(0x400))
at(0, 0x1FD), o('', b2(0x300)), at(0, 0x1FF), o('', b2(0x320))
at(0, 0x300), count(0xD010, 'FBED4D')
at(0, 0x320), count(0xD012, 'FBED4D')
at(0, 0x3000)                                                                      # the default score table: 01 at its start, a name in each entry
for i in range(8):
    o('%02x%02x%02x%02x%02x%02x%02x%02x' % (1 if i == 0 else 0x20 + i, i, 0, 1, i, 0x41 + i, 0x42 + i, 0x43))
at(0, 0x303E), o('4F01')      # 01 at its start and end and 4F before that: the core waits for them
at(0, 0x400)
o('F3'), o('31', b2(0xDFF0)), o('ED5E'), o('3E', b1(1)), o('ED47')
o('21', b2(0x2000)), o('11', b2(0xC000)), o('01', b2(0x1000)), o('EDB0')          # the sprites
o('21', b2(0x3000)), o('11', b2(0xE160)), o('01', b2(0x0040)), o('EDB0')          # the scores
o('21', b2(0)), o('22', b2(0xD010)), o('22', b2(0xD012)), o('22', b2(0xD020)), o('FB')
loop = pc
lcg(0xD000)
o('7C'), o('E6', b1(7)), o('D3', b1(0))                                            # ROM bank
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')  # a byte there
o('7C'), o('E6', b1(0x0F)), o('F6', b1(0xC0)), o('57'), o('1A'), o('A9'), o('12')  # into a sprite
o('7C'), o('E6', b1(0x0F)), o('F6', b1(0xF0)), o('57'), o('79'), o('12'), o('1A')  # shared RAM, there and back
o('32', b2(0xD004))
o('7D'), o('E6', b1(0x0F)), o('F6', b1(0xE0)), o('6F'), o('26', b1(0xEF)), o('71'), o('23'), o('71')           # the CALC1 chip: two bytes in, five out
for a in (0xEFE4, 0xEFE5, 0xEFF1, 0xEFF2, 0xEFF4):
    o('3A', b2(a)), o('32', b2(0xD030 + (a & 7)))
o('7B'), o('E6', b1(0x3F)), o('C2', b2(loop))
o('D3', b1(2)), o('2A', b2(0xD020)), o('23'), o('22', b2(0xD020))                  # now and then: the sub CPU's NMI
o('7D'), o('E6', b1(0x07)), o('C2', b2(loop))
o('21', b2(0xE168)), o('34'), o('C3', b2(loop))                                    # and a score
# sub CPU: mode 2, vector FD
at(0x20000, 0), o('C3', b2(0x400))
at(0x20000, 0x1FD), o('', b2(0x300))
at(0x20000, 0x300), count(0xE210, 'FBED4D')
at(0x20000, 0x66), count(0xE212, 'ED45')
at(0x20000, 0x400)
o('F3'), o('31', b2(0xEFF0)), o('ED5E'), o('3E', b1(1)), o('ED47')
o('21', b2(0x2000)), o('11', b2(0xC000)), o('01', b2(0x1600)), o('EDB0')           # both tile planes and the palette
o('21', b2(0)), o('22', b2(0xE210)), o('22', b2(0xE212)), o('22', b2(0xE220)), o('22', b2(0xE222)), o('FB')
loop = pc
lcg(0xE200)
o('7C'), o('E6', b1(0x17)), o('D3', b1(0)), o('7D')                                # bank, sometimes the flip, and scroll
for p in (4, 6, 8, 0x0A, 0x0C):
    o('D3', b1(p)), o('AC')
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')
o('7C'), o('E6', b1(0x0F)), o('F6', b1(0xC0)), o('57'), o('1A'), o('A9'), o('12')  # a tile
o('DB', b1(0x20)), o('32', b2(0xE226))                                             # the first player's controls
o('DB', b1(0x0E)), o('47'), o('E6', b1(1)), o('20', b1(9)), o('DB', b1(2)), o('32', b2(0xE224)), o('21', b2(0xE220)), o('34')     # an answer
o('78'), o('E6', b1(2)), o('20', b1(3)), o('79'), o('D3', b1(2))                    # a command
o('3A', b2(0xE200)), o('E6', b1(0x1F)), o('C2', b2(loop)), o('79'), o('D3', b1(0x28)), o('C3', b2(loop))
# sound CPU
at(0x40000, 0), o('C3', b2(0x400))
at(0x40000, 0x38), o('F5'), o('3E', b1(0x27)), o('D3', b1(2)), o('3E', b1(0x15)), o('D3', b1(3)), o('F1'), count(0xC010, 'FBED4D')
at(0x40000, 0x66), o('F5'), o('DB', b1(6)), o('32', b2(0xC014)), o('F1'), count(0xC012, 'ED45')
at(0x40000, 0x400)
o('F3'), o('31', b2(0xDFF0)), o('ED56'), o('21', b2(0)), o('22', b2(0xC010)), o('22', b2(0xC012))
ym = [(7, 0x38), (0, 0x40), (1, 1), (2, 0x93), (3, 0), (8, 0x0F), (9, 0x0C), (10, 0x1F), (6, 9), (11, 0x80), (13, 0x0E),
      (0x24, 0xE0), (0x25, 0), (0x27, 0x15), (0xB0, 0x07), (0xA4, 0x22), (0xA0, 0x69)]
ym += [(r + 4 * k, v) for k in range(4) for r, v in ((0x30, 1 + k), (0x40, 8), (0x50, 0x1F), (0x60, 5), (0x70, 2), (0x80, 0x17))] + [(0x28, 0xF0)]
for r, v in ym:
    o('3E', b1(r)), o('D3', b1(2)), o('3E', b1(v)), o('D3', b1(3)), o('DB', b1(2)), o('07'), jr('38', pc - 3)
o('3E', b1(0x81)), o('D3', b1(4)), o('3E', b1(0x10)), o('D3', b1(4)), o('3E', b1(0x82)), o('D3', b1(4)), o('3E', b1(0x22)), o('D3', b1(4))      # two samples
o('FB')
loop = pc
lcg(0xC000)
o('7C'), o('E6', b1(7)), o('D3', b1(0))
o('DB', b1(4)), o('32', b2(0xC005))                                                # the sample chip's state
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')
o('7C'), o('E6', b1(0x3F)), o('57'), o('1A'), o('81'), o('32', b2(0xC004))          # both ROM halves
o('3A', b2(0xC000)), o('E6', b1(0x0F)), o('C2', b2(loop))
o('3A', b2(0xC014)), o('D3', b1(6))                                                # an answer to the sub CPU
o('F3'), o('AF'), o('D3', b1(2)), o('79'), o('D3', b1(3)), o('FB'), o('C3', b2(loop))   # a new pitch
open(sys.argv[1], 'wb').write(img)
