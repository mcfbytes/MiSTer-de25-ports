#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up ROM set for appoooh_emu.sh: random graphics and samples and a small Z80 program of our own. No game data.
usage: appoooh_prog.py OUTFILE GAME SEED   GAME appoooh (index 0) or robowres (index 1, whose first 32 KiB are encrypted)
The program fills the picture's RAM, then changes it, reads every ROM bank and input port, and writes the four sound chips
and the control port at random; the picture's interrupt counts."""
import random
import re
import sys

out, game, seed = sys.argv[1], sys.argv[2], int(sys.argv[3])
rnd = random.Random(seed)
SIZE, SP, W, V, BASE, MASK, CTRL = {
    'appoooh': (0x34220, 0xEFF0, 0xE100, 0xF000, 0xA0, 0x3F, 0x72),
    'robowres': (0x50220, 0xEFF0, 0xE100, 0xF000, 0xA0, 0x3F, 0x72)}[game]
rom = bytearray(rnd.getrandbits(8) for _ in range(SIZE))
ops = {}            # address: (byte, it is an opcode)
pc = 0


def put(b, op):
    global pc
    ops[pc] = (b & 255, op)
    pc += 1


def o(code, *args):
    """code: the opcode bytes in hex; args: (value, bytes) operands"""
    for b in bytes.fromhex(code):
        put(b, True)
    for v, n in args:
        for k in range(n):
            put(v >> 8 * k, False)


b1, b2 = lambda v: (v, 1), lambda v: (v, 2)
o('C3', b2(0x100))
pc = 0x66                                   # the interrupt
o('F5'), o('E5'), o('2A', b2(W + 6)), o('23'), o('22', b2(W + 6))
o('E1'), o('F1'), o('ED45')
pc = 0x100
o('F3'), o('31', b2(SP))
o('AF'), o('D3', b1(4))
o('21', b2(BASE << 8)), o('11', b2(V)), o('01', b2(0x1000)), o('EDB0')      # the picture's RAM from ROM
o('21', b2(0x1234 + seed)), o('22', b2(W))
o('3E', b1(1)), o('D3', b1(4))
loop = pc
o('2A', b2(W)), o('54'), o('5D'), o('29'), o('29'), o('19'), o('11', b2(13849)), o('19'), o('22', b2(W))     # HL = 5 HL + c
o('7C'), o('E6', b1(0x0F)), o('F6', b1(V >> 8)), o('57'), o('5D')            # DE: a place in the picture's RAM
o('ED5F'), o('AC'), o('12'), o('1A'), o('4F')                                # R xor H there, and back
o('7C'), o('E6', b1(MASK)), o('C6', b1(BASE)), o('57'), o('1A'), o('81'), o('4F')     # a byte of ROM
for port in (0, 1, 3, 4):
    o('DB', b1(port)), o('81'), o('4F')
o('21', b2(0x3000)), o('16', b1(0)), o('59'), o('19'), o('7E'), o('81'), o('4F')      # a byte of the first ROMs
o('3A', b2(W + 4)), o('0F'), o('A9'), o('32', b2(W + 4))
o('D3', b1(0)), o('3A', b2(W)), o('D3', b1(1)), o('3A', b2(W + 1)), o('D3', b1(2))
o('21', b2(W + 5)), o('35'), o('7E'), o('E6', b1(0x0F)), o('C2', b2(loop))
o('3A', b2(W + 1)), o('E6', b1(CTRL)), o('F6', b1(1)), o('D3', b1(4))         # each 16 rounds: flip, priority, ROM bank
o('7E'), o('B7'), o('C2', b2(loop))
o('3A', b2(W + 1)), o('D3', b1(3)), o('C3', b2(loop))                        # each 256: a sample


def table(name):
    m = re.search(name + r"=\d+'h([0-9a-f]+);", open('rtl/segacrp2_315_5179.sv').read())
    return int(m.group(1), 16)


def decrypt(v, a, opcode, t={}):
    if not t:
        t.update(x=table('XOR_TABLE'), s=table('SWAP_TABLE'), p=table('PERMUTATION_BITS'))
    entry = 0 if opcode else 1
    for k, b in enumerate((0, 3, 6, 9, 12, 14)):
        entry |= (a >> b & 1) << k + 1
    p = t['p'] >> 12 * (t['s'] >> 4 * entry & 15)
    r = v & 0xAA
    for k, b in enumerate((6, 4, 2, 0)):
        r |= (v >> (p >> 3 * k & 7) & 1) << b
    return r ^ (t['x'] >> 8 * entry & 255)


for a, (b, op) in ops.items():
    if game == 'robowres':
        b = next(v for v in range(256) if decrypt(v, a, op) == b)
    rom[a] = b
open(out, 'wb').write(rom)
print('appoooh_prog: %s, seed %d, %d bytes of program' % (game, seed, len(ops)))
