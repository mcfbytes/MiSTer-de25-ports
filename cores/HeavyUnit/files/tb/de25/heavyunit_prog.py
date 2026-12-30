#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for heavyunit_emu.sh: noise for the graphics and four small programs of our own (three Z80s, the 8051). No game data.
usage: heavyunit_prog.py OUTFILE SEED"""
import random
import sys

rnd = random.Random(int(sys.argv[2]))
img = bytearray(rnd.getrandbits(8) for _ in range(0x2C1000))
for t in range(0, 0x4000, 5):                 # some empty sprites and tiles, as in a game
    img[0x41000 + 128 * t:0x41000 + 128 * t + 128] = bytes(128)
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


# main CPU: interrupts by mode 2, vectors FF and FD
at(0, 0)
o('C3', b2(0x400))
at(0, 0x1FD), o('', b2(0x300)), at(0, 0x1FF), o('', b2(0x320))
at(0, 0x300), count(0xD010, 'FBED4D')
at(0, 0x320), count(0xD012, 'FBED4D')
at(0, 0x400)
o('F3'), o('31', b2(0xDFF0)), o('ED5E'), o('3E', b1(1)), o('ED47')
o('21', b2(0x2000)), o('11', b2(0xC000)), o('01', b2(0x1000)), o('EDB0')          # the sprites
o('21', b2(0)), o('22', b2(0xD010)), o('22', b2(0xD012)), o('22', b2(0xD020)), o('FB')
loop = pc
lcg(0xD000)
o('7C'), o('E6', b1(7)), o('D3', b1(0))                                            # ROM bank
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')  # a byte there
o('7C'), o('E6', b1(0x0F)), o('F6', b1(0xC0)), o('57'), o('1A'), o('A9'), o('12')  # into a sprite
o('7C'), o('E6', b1(0x0F)), o('F6', b1(0xF0)), o('57'), o('79'), o('12'), o('1A')  # shared RAM, there and back
o('32', b2(0xD004)), o('7B'), o('E6', b1(0x3F)), jr('20', loop)
o('D3', b1(2)), o('2A', b2(0xD020)), o('23'), o('22', b2(0xD020))                  # now and then: the sub CPU's NMI
o('7D'), o('E6', b1(0x1F)), o('C2', b2(loop))
o('21', b2(0xE198)), o('34'), o('C3', b2(loop))                                    # and a score
# sub CPU
at(0x20000, 0), o('C3', b2(0x400))
at(0x20000, 0x38), o('F5'), o('D3', b1(0x0E)), o('F1'), count(0xD210, 'FBED4D')
at(0x20000, 0x66), count(0xD212, 'ED45')
at(0x20000, 0x400)
o('F3'), o('31', b2(0xDFF0)), o('ED56')
o('21', b2(0x2000)), o('11', b2(0xC000)), o('01', b2(0x0800)), o('EDB0')           # tiles
o('11', b2(0xD000)), o('01', b2(0x0200)), o('EDB0'), o('11', b2(0xD800)), o('01', b2(0x0200)), o('EDB0')     # palette
o('21', b2(0xE000)), o('11', b2(0xE001)), o('01', b2(0x01FF)), o('36', b1(0)), o('EDB0')
o('21', b2(0)), o('22', b2(0xD210)), o('22', b2(0xD212)), o('22', b2(0xD220)), o('22', b2(0xD222))
for i in range(5):                                                                 # the default score table: a name in each entry
    for k in (5, 6, 7):
        o('3E', b1(0x41 + i)), o('32', b2(0xE190 + 8 * i + k))
o('AF'), o('32', b2(0xE190)), o('3E', b1(0x50)), o('32', b2(0xE1B7)), o('FB')
loop = pc
lcg(0xD200)
o('7C'), o('E6', b1(0xC3)), o('D3', b1(0)), o('7D'), o('D3', b1(6)), o('7C'), o('D3', b1(8))                 # bank and scroll
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')
o('7C'), o('E6', b1(7)), o('F6', b1(0xC0)), o('57'), o('1A'), o('A9'), o('12')      # a tile
o('DB', b1(0x0C)), o('47'), o('E6', b1(4)), o('20', b1(9)), o('DB', b1(4)), o('32', b2(0xD224)), o('21', b2(0xD220)), o('34')     # an answer
o('78'), o('E6', b1(8)), o('20', b1(3)), o('79'), o('D3', b1(4))                    # a command
o('3A', b2(0xD200)), o('E6', b1(0x1F)), o('C2', b2(loop)), o('79'), o('D3', b1(2)), o('C3', b2(loop))
# sound CPU
at(0x30000, 0), o('C3', b2(0x400))
at(0x30000, 0x38), o('F5'), o('3E', b1(0x27)), o('D3', b1(2)), o('3E', b1(0x15)), o('D3', b1(3)), o('F1'), count(0xC010, 'FBED4D')
at(0x30000, 0x66), o('F5'), o('DB', b1(4)), o('32', b2(0xC014)), o('F1'), count(0xC012, 'ED45')
at(0x30000, 0x400)
o('F3'), o('31', b2(0xC7F0)), o('ED56'), o('21', b2(0)), o('22', b2(0xC010)), o('22', b2(0xC012))
ym = [(7, 0x38), (0, 0x40), (1, 1), (2, 0x93), (3, 0), (8, 0x0F), (9, 0x0C), (10, 0x1F), (6, 9), (11, 0x80), (13, 0x0E),
      (0x24, 0xE0), (0x25, 0), (0x27, 0x15), (0xB0, 0x07), (0xA4, 0x22), (0xA0, 0x69)]
ym += [(r + 4 * k, v) for k in range(4) for r, v in ((0x30, 1 + k), (0x40, 8), (0x50, 0x1F), (0x60, 5), (0x70, 2), (0x80, 0x17))] + [(0x28, 0xF0)]
for r, v in ym:
    o('3E', b1(r)), o('D3', b1(2)), o('3E', b1(v)), o('D3', b1(3)), o('DB', b1(2)), o('07'), jr('38', pc - 3)
o('FB')
loop = pc
lcg(0xC000)
o('7C'), o('E6', b1(3)), o('D3', b1(0))
o('7C'), o('E6', b1(0x3F)), o('F6', b1(0x80)), o('57'), o('5D'), o('1A'), o('4F')
o('7C'), o('E6', b1(0x3F)), o('57'), o('1A'), o('81'), o('32', b2(0xC004))          # both ROM halves
o('3A', b2(0xC000)), o('E6', b1(0x0F)), o('C2', b2(loop))
o('F3'), o('AF'), o('D3', b1(2)), o('79'), o('D3', b1(3)), o('FB'), o('C3', b2(loop))   # a new pitch
# the 8051: it lets the sub CPU go (P3.1 is high after reset), answers each command and uses its harder instructions
at(0x40000, 0), o('0130'), at(0x40000, 0x30)
o('758130'), o('7800'), o('758920'), o('758C9C'), o('D28C')                         # stack, R0, timer 0
loop = pc
o('120080'), o('30B203'), o('02' + '%04x' % loop)                                    # JNB P3.2: a command waits
o('C280'), o('E590'), o('D280'), o('FA')                                             # P0.0 low: the command is on P1
o('6433'), o('2B'), o('F590'), o('C281'), o('D281'), o('FB')                         # the answer, P0.1 rising
o('C284'), o('D284'), o('02' + '%04x' % loop)
at(0x40000, 0x80)
o('E8'), o('08'), o('75F007'), o('84'), o('C0E0'), o('E5F0'), o('75F01D'), o('A4'), o('25F0'), o('D0F0'), o('25F0'), o('D4'), o('F9')
o('5380F3'), o('E8'), o('540C'), o('4280'), o('E5A0'), o('2B'), o('FB')              # P0.3:2 select, P2 read
o('E8'), o('547F'), o('4440'), o('F9'), o('EB'), o('F7'), o('E7'), o('900100'), o('E8'), o('93'), o('F5F0'), o('E58A'), o('22')
open(sys.argv[1], 'wb').write(img)
