# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/jag_core.sh's program: a BIOS image and a cartridge image, as $readmemh words the way a file arrives (low byte
# first). 68000: fills, copies, cartridge reads of each size. GPU and DSP: loops of DRAM (and, DSP, cartridge) traffic.
# Object processor: one bitmap. Blitter: random blits. All of it once per DRAM and ROM speed setting. No game data.
# usage: jag_prog.py DIR [SEED [MEMCON1 ...]]
import os
import random
import sys

out, seed = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1
speeds = [int(x, 0) for x in sys.argv[3:]] or [0x1865]
R = random.Random(seed)
b = bytearray()


def w(*a):
    for x in a: b.extend((x & 0xFFFF).to_bytes(2, 'big'))
def l(x): w(x >> 16, x)
def mw(v, a): w(0x33FC, v); l(a)
def ml(v, a): w(0x23FC); l(v & 0xFFFFFFFF); l(a)
def back(op, p): w(op); w((p - len(b)) & 0xFFFF)


def skip():             # Jaguar.sv patches the BIOS bytes at 136E and 19C6: branch over them
    for hole in (0x136E, 0x19C6):
        if hole - 0x140 <= len(b) <= hole:
            w(0x6000); w(hole + 0x10 - len(b))
            while len(b) < hole + 0x10: w(0x4E71)


def risc(code):         # the shared GPU and DSP instructions this program needs
    g = []
    for i in code:
        if i[0] == 'movei': g += [38 << 10 | i[2], i[1] & 0xFFFF, i[1] >> 16]
        else: g.append(i[0] << 10 | (i[1] & 31) << 5 | i[2])
    return g


def loop(ram, setup, body, counter):   # setup; body and a pause, COUNTER times; again. r12 to r14 are its own
    n = sum(3 if i[0] == 'movei' else 1 for i in setup) + 6
    g = risc(setup + [('movei', ram, 12), ('movei', ram + 2 * n, 14)] + body)
    g.append(35 << 10 | 31 << 5 | 13)               # moveq #31,r13
    g += [6 << 10 | 1 << 5 | 13, 53 << 10 | 30 << 5 | 1, 57 << 10]     # subq #1,r13; jr nz back to it; nop
    g += [6 << 10 | 1 << 5 | counter, 52 << 10 | 14 << 5 | 1, 57 << 10, 52 << 10 | 12 << 5, 57 << 10]   # jump nz,(r14); jump (r12)
    if len(g) & 1: g.append(57 << 10)
    return g


def start(g, ram, pc, ctrl, end):
    ml(0x00070007, end)
    for i in range(0, len(g), 2): ml(g[i] << 16 | g[i + 1], ram + 2 * i)
    ml(ram, pc); ml(1, ctrl)


l(0x4000); l(0xE00008)
# the BIOS ROM is 8 bits wide and the cartridge 32: the program goes on in DRAM, where MEMCON1's ROM width does not matter
mw(0x1879, 0xF00000); mw(0x35CC, 0xF00002)
w(0x41F9); l(0xE00000); w(0x43F9); l(0x30000); w(0x323C); count = len(b); w(0)
p = len(b); w(0x22D8); back(0x51C9, p); w(0x4EF9); l(0x30000 + len(b) + 4)
mw(speeds[0], 0xF00000)
w(0x41F9); l(0x10000); w(0x203C); l(0x12345678); w(0x323C, 1023)
p = len(b); w(0x20C0); w(0x0680); l(0x0103050B); back(0x51C9, p)      # 4 KB of fill
LD, ST, LDW, STW, LDB, STB, LDP, STP, ADD = 41, 47, 40, 46, 39, 45, 42, 48, 0
# GPU: phrase, long, word and byte cycles; r0 and r9 sources, r5 destination
gpu = loop(0xF03000, [('movei', 0x10000, 0), ('movei', 0x18000, 5), ('movei', 100, 2)],
           [(LDP, 0, 3), (STP, 5, 3), (LD, 0, 4), (ST, 5, 4), (2, 8, 0), (2, 4, 5), (LDW, 0, 6), (STW, 5, 6), (LDB, 0, 7), (STB, 5, 7)], 2)
start(gpu, 0xF03000, 0xF02110, 0xF02114, 0xF0210C)
# DSP: DRAM and cartridge longs, a store, and a sample to both DACs
dsp = loop(0xF1B000, [('movei', 0x10400, 0), ('movei', 0x1C000, 5), ('movei', 200, 2), ('movei', 0x800010, 8), ('movei', 0xF1A148, 9), ('movei', 0xF1A14C, 10)],
           [(LD, 0, 3), (LD, 8, 4), (ADD, 4, 3), (ST, 5, 3), (2, 4, 0), (2, 4, 8), (2, 4, 5), (LDW, 8, 6), (STB, 5, 6),
            (ST, 9, 3), (ST, 10, 6)], 2)
start(dsp, 0xF1B000, 0xF1A110, 0xF1A114, 0xF1A10C)


def q(v, a): ml(v >> 32, a); ml(v, a + 4)
q(0 | (10 << 3) | (200 << 14) | ((0x8020 >> 3) << 24) | ((0x10000 >> 3) << 43), 0x8000)
q(16 | (4 << 12) | (1 << 15) | (20 << 18) | (20 << 28), 0x8008); q(4, 0x8020)
for v, a in [(523, 0x3E), (844, 0x2E), (1713, 0x30), (125, 0x32), (1741, 0x34), (831, 0x36), (0, 0x40), (8, 0x42), (8, 0x46), (400, 0x48),
             (131, 0x38), (131, 0x3A), (1665, 0x3C), (518, 0x44)]: mw(v, 0xF00000 + a)
mw(0x8000, 0xF00020); mw(0, 0xF00022); mw(0x06C7, 0xF00028)
ml(0x10, 0xF1A150); ml(0x5, 0xF1A154)                                   # the DACs' own clock


def blit(a1, f1, p1, a2, f2, p2, cmd, cnt):
    skip()
    for o, v in [(0, a1), (4, f1), (8, 0), (0xC, p1), (0x10, 0), (0x18, 0), (0x24, a2), (0x28, f2), (0x30, p2), (0x34, 0), (0x3C, cnt), (0x38, cmd)]:
        ml(v, 0xF02200 + o)
    w(0x2039); l(0xF02238); w(0x0800, 0); w(0x67F4)
def cart(dst):           # 64 longs, 64 words, 64 bytes from the cartridge, stored and summed
    skip()
    w(0x41F9); l(0x800000 + 4 * R.randrange(0, 2000)); w(0x43F9); l(dst); w(0x7000)
    w(0x323C, 63); p = len(b); w(0x2418); w(0xD082); w(0x22C2); back(0x51C9, p)
    w(0x323C, 63); p = len(b); w(0x3418); w(0xD042); w(0x32C2); back(0x51C9, p)
    w(0x323C, 63); p = len(b); w(0x1418); w(0xD002); w(0x12C2); back(0x51C9, p)
    w(0x22C0)
for n, sp in enumerate(speeds):
    skip(); mw(sp, 0xF00000); cart(0x40000 + 0x1000 * n)
    for k in range(max(6, 44 // len(speeds))):
        s = 0x10000 + 8 * R.randrange(0, 64)
        d = R.choice([0x10000 + 8 * R.randrange(64, 200), 0x10800 + 8 * R.randrange(0, 100), 0x20000 + 8 * R.randrange(0, 2000)])
        px = R.choice([3, 4, 4, 5]); z = px == 4 and R.random() < .4; f = 0x4000 | px << 3 | (0 if R.random() < .7 else 0x10000) | (0x41 if z else 0)
        cmd = 1 | R.choice([0xC, 6, 8, 0xE, 3]) << 21 | (8 if R.random() < .6 else 0)
        if z: cmd |= 0x32 | R.choice([1, 2, 4, 7]) << 18
        elif R.random() < .2: cmd |= 1 << 16
        blit(d, f, R.randrange(0, 4), s, f, R.randrange(0, 4), cmd, 0x10000 | R.randrange(8, 65))
if os.environ.get('JAG_CDCMD') == '1':     # the CD unit's commands, its status and answers read back into DRAM, at each speed
    CD = [0x0300, 0x1501, 0x1000, 0x1102, 0x1200, 0x0101, 0x1000, 0x1105, 0x124A, 0x0400, 0x0500, 0x0902, 0x0D00, 0x1001, 0x1130, 0x1210, 0x0200,
          0x1503, 0x1000, 0x1104, 0x1220, 0x2000, 0x2100, 0x2202, 0x2300, 0x2410, 0x2520, 0x2600, 0x1400, 0x1800, 0x5000, 0x5400, 0x7001, 0x1063, 0x117F]
    w(0x45F9); l(0xDFFF00); w(0x43F9); l(0x60000)
    for n, sp in enumerate(speeds):
        skip(); mw(sp, 0xF00000); w(0x257C); l(0x7F | R.randrange(8) << 16); w(0); w(0x257C); l(R.randrange(8)); w(0x10)
        for v in CD[n % 5:] + CD[:n % 5]:
            skip(); w(0x357C, v, 0x000A)
            w(0x323C, R.randrange(4, 40)); p = len(b); w(0x22EA, 0); w(0x32EA, 0x000A); w(0x22EA, 0x0010); back(0x51C9, p)
skip()
w(0x41F9); l(0x10000); w(0x43F9); l(0x78000); w(0x323C, 127)
p = len(b); w(0x22D8); w(0x32D8); w(0x12E8, 2); w(0x12E8, 3); w(0x5489); back(0x51C9, p)
ml(0xCAFEF00D, 0x1FFF00); w(0x60FE)
assert len(b) <= 16384, len(b)
b[count:count + 2] = ((len(b) + 3) // 4 - 1).to_bytes(2, 'big')
c = bytes(R.randrange(256) for _ in range(16384))
for name, d in (('bios', bytes(b) + bytes(16384 - len(b))), ('cart', c)):
    open('%s/%s.hex' % (out, name), 'w').write('\n'.join('%02x%02x' % (d[i + 1], d[i]) for i in range(0, 16384, 2)) + '\n')
print('jag_prog: seed %d, %d bytes of program, MEMCON1 %s' % (seed, len(b), ' '.join('%04x' % s for s in speeds)))
