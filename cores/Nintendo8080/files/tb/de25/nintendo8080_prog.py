#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up ROM set for nintendo8080_emu.sh in the order of the released Sheriff.mra (0x4000 CPU, 0x400 sound CPU, 0x400 colour
PROM): random bytes, a small 8080 program and a small 8035 program of our own. No game data.
usage: nintendo8080_prog.py OUTFILE SEED
8080: fills the picture's RAM, then for ever writes and reads it at random places, reads ROM and every port, and writes shifter,
sound latches and colour mode; both picture interrupts count, and the sixth one makes a new high score.
8035: a loop that mixes its ports, its ROM and its RAM and drives the DAC bit."""
import random
import sys

out, seed = sys.argv[1], int(sys.argv[2])
rnd = random.Random(seed)
rom = bytearray(rnd.getrandbits(8) for _ in range(0x4800))
pc = 0


def o(code, *words):
    """code: hex bytes; words: 16-bit operands behind them"""
    global pc
    for b in bytes.fromhex(code) + b''.join(bytes((w & 255, w >> 8)) for w in words):
        rom[pc] = b
        pc += 1


SEED, CNT = 0x7000, 0x7002
o('C3', 0x100)
for v in (0x08, 0x10):                       # RST 1 and RST 2, the picture's two interrupts
    pc = v
    o('C3', 0x40)
pc = 0x40
o('F5E5'), o('2A', CNT), o('23'), o('22', CNT), o('7D'), o('FE06')
o('C2', pc + 6), o('32', 0x60F2)             # the sixth: a byte of the score table
o('E1F1FBC9')
pc = 0x100
o('F3'), o('31', 0x6000), o('21', 0x1234 + seed), o('11', 0x3DB7), o('0E00')
fill = pc
o('E5' + '19E5' * 15 + '0D'), o('C2', fill)          # 256 times 32 bytes, downwards from 6000
o('31', 0x7F00), o('21', 0x4321 + seed), o('22', SEED), o('21', 0), o('22', CNT), o('FB')
loop = pc
o('2A', SEED), o('545D292919'), o('11', 13849), o('19'), o('22', SEED)       # HL = 5 HL + c
o('7CE61FF640575D'), o('2A', CNT), o('7DAA'), o('12'), o('1A'), o('4F')          # a place in the picture: written, read
o('7AE63F577B5F1A814F')                                                       # the ROM at the same offset
for port in range(5):
    o('DB%02X814F' % port)
o('D302'), o('3A', SEED + 1), o('D303'), o('DB03814F')                           # shift count, shift data, the result
o('79'), o('32', SEED + 4), o('3A', SEED + 5), o('3D'), o('32', SEED + 5), o('E607'), o('C2', loop)
o('79D304'), o('3A', SEED + 1), o('D305'), o('D306')                   # each eighth: sounds, colour mode, flip
o('C3', loop)

snd = 0x4000
prog = bytes.fromhex('0410') + bytes(5) + bytes.fromhex('83') + bytes(8) + bytes.fromhex(
    '09' '68' 'A3' '3A' 'A8' '18' '20' '60' 'A0' '0A' '6A' '2611' '4616' 'E910' '0410')
rom[snd:snd + len(prog)] = prog
open(out, 'wb').write(rom)
print('nintendo8080_prog: seed %d, 8080 program to %04x' % (seed, pc))
