#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up ROM set for docastle_emu.sh in the order of the released MRA files (48400 hex bytes, index 0): random bytes and three
small Z80 programs of our own. No game data.   usage: docastle_prog.py OUTFILE PROFILE SEED   PROFILE castle, runrun or soccer
Main CPU: programs the CRTC, fills the picture's RAMs and the sprite list, then for ever changes them, reads ROM and RAM, exchanges
bytes with the sub CPU (which stalls it), kicks the watchdog and drives the sample player. Sub CPU: reads the inputs, writes the four
sound chips, answers. Sprite CPU: copies the sprite list and drives the CF37201. All interrupts count."""
import random
import sys

out, profile, seed = sys.argv[1], sys.argv[2], int(sys.argv[3])
R, S, N, P, C = {                # main: work RAM, sprites, the sub CPU's NMI; sub: sound chips, exchange
    'castle': (0x8000, 0x9800, 0xE000, 0xE000, 0xA000),
    'runrun': (0x2000, 0x3800, 0xB800, 0xA000, 0xE000),
    'soccer': (0x4000, 0x5800, 0xE000, 0xE000, 0xA000)}[profile]
rnd = random.Random(seed)
rom = bytearray(rnd.getrandbits(8) for _ in range(0x48400))
base = pc = 0


def o(code, *words):
    """code: hex bytes; words: 16-bit operands behind them"""
    global pc
    for b in bytes.fromhex(code) + b''.join(bytes((w & 255, w >> 8)) for w in words):
        rom[base + pc] = b
        pc += 1


def lfsr(at):                    # HL = 5 HL + c, kept in RAM
    o('2A', at), o('545D292919'), o('11', 13849), o('19'), o('22', at)


# ---- main CPU
o('C3', 0x100)
pc = 0x38
o('F5E5'), o('2A', R + 6), o('23'), o('22', R + 6), o('E1F1FBC9')
pc = 0x100
o('F3'), o('31', R + 0x17F0), o('ED56'), o('21', 0x0400), o('06120E00')
k = pc
o('79D3007ED302230C'), o('10%02X' % ((k - pc - 2) & 255))
rom[0x400:0x412] = bytes.fromhex('262022621F08181C00070000008000820000')      # the CRTC's 18 registers
o('21', 0x0800), o('11', 0xB000), o('01', 0x0800), o('EDB0')
o('21', 0x1000), o('11', S), o('01', 0x0200), o('EDB0')
o('21', 0x1234 + seed), o('22', R), o('21', 0), o('22', R + 6), o('FB')
loop = pc
lfsr(R)
o('7CE607F6B0575DED5FAC121A4F')                                      # a tile or colour byte: written, read back
o('7C0F0F0FE601F6%02X57' % (S >> 8)), o('5D7CAD12')                    # a byte of the sprite list
o('7CE61FF660575D1A814F')                                             # ROM
o('16%02X5D7D121A814F' % ((R >> 8) + 8))                              # work RAM
o('79'), o('32', 0xA000), o('3A', 0xA000), o('814F')                  # to the sub CPU and back: both stall this one
o('7C'), o('32', N), o('32', 0xA800), o('7D'), o('32', 0xC000), o('3A', 0xC000), o('81'), o('32', R + 4)
o('C3', loop)
# ---- sub CPU
base, pc = 0x10000, 0
o('C3', 0x100)
pc = 0x38
o('F5'), o('3A', 0x8006), o('3C'), o('32', 0x8006), o('F1FBC9')
pc = 0x66
o('F5'), o('3A', 0x8007), o('3C'), o('32', 0x8007), o('F1ED45')
pc = 0x100
o('F3'), o('31', 0x87F0), o('ED56AF'), o('32', 0x8006), o('32', 0x8007), o('32', 0x8008), o('21', 0x4321 + seed), o('22', 0x8000), o('FB')
loop = pc
lfsr(0x8000)
o('3A', 0x8008), o('3C'), o('32', 0x8008), o('E680477DE607B05F16C01A814F')       # an input port; A7 turns the picture each 128 rounds
o('7D'), o('32', P), o('7C'), o('32', P + 0x400), o('AD'), o('32', P + 0x800), o('79'), o('32', P + 0xC00)
o('3A', C), o('81'), o('32', C), o('16845D121A814F')
o('C3', loop)
# ---- sprite CPU, 256 bytes
base, pc = 0x14000, 0
o('C3', 0x80)
pc = 0x38
o('F5'), o('3A', 0x4000), o('3C'), o('32', 0x4000), o('32', 0xC000), o('32', 0xC001), o('F1FBC9')
pc = 0x66
o('F5'), o('3A', 0x4001), o('3C'), o('32', 0x4001), o('F1ED45')
pc = 0x80
o('F3'), o('31', 0x4700), o('ED56AF'), o('32', 0x4000), o('32', 0x4001), o('FB')
loop = pc
o('21', 0x8000), o('11', 0x4321), o('01', 0x200), o('EDB0'), o('21', 0x4321), o('11', 0xC000), o('01', 0x40), o('EDB0')
o('3E20'), o('32', 0xC432), o('AF'), o('32', 0xC432), o('C3', loop)
open(out, 'wb').write(rom)
print('docastle_prog: %s, seed %d' % (profile, seed))
