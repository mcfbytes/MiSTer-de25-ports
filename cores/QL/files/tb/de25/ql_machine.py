#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The two programs of tb/de25/ql_machine.sh, made here so that no ROM of the machine is needed: OUT/os.hex, 68000 code for the
QL's ROM and the Gold Card's boot ROM (16-bit words), and OUT/ipc.hex, 8049 code for the keyboard controller.
usage: ql_machine.py OUTDIR MODE SEED   MODE 0..3: the core's RAM setting (128k, 640k, 896k, 4096k)
The 68000 program sets up every register, talks to the SD card (read a block, write it elsewhere, read that back, compare) and
then runs random reads, writes and arithmetic over RAM, screen, ROM, the ZX8302, the microdrive and the mouse for ever."""
import random
import sys

out, mode, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
R = random.Random(seed)
code, fix, lab = [], [], {}
W = lambda *w: code.extend(x & 0xFFFF for x in w)
here = lambda: 0x400 + 2 * len(code)
hi = lambda a: ((a >> 16) & 0xFFFF, a & 0xFFFF)


def label(n):
    lab[n] = here()


def br(op, n):                                  # a branch with a 16-bit distance
    W(op, 0)
    fix.append((len(code) - 1, n))


DATA = [(0x20000, 0x3BFFF)] + {0: [], 1: [(0x40000, 0xBFFFF)], 2: [(0x40000, 0xFFFFF)], 3: [(0x60000, 0x3FFFFF)]}[mode]
RAMCODE, SDBUF, SDBUF2, MARK = 0x3C000, 0x3D000, 0x3D400, 0x3DFF0


def addr(align=2):
    a, b = R.choice(DATA)
    if R.random() < .5:                         # few addresses, so that they are read back
        a += 0x100 * R.randrange(8)
        b = a + 0x3F
    return R.randrange(a, b - 8) // align * align


# ---- registers, interrupts on
W(0x46FC, 0x2700)
for n in range(8):
    W(0x203C | n << 9, *hi(R.getrandbits(32)))
for n in range(7):
    W(0x207C | n << 9, *hi(addr()))
for n in (0, 4, 8): W(0x42B9, *hi(MARK + n))
if mode == 3:                                   # the Gold Card's start: copy the boot ROM to the shadow RAM, switch over
    W(0x207C, 0, 0); W(0x227C, 0, 0); W(0x303C, 0x1FFF)
    label('copy'); W(0x22D8); br(0x51C8, 'copy')
    W(0x13FC, 0, *hi(0x1C060))
W(0x46FC, 0x2000)

# ---- the QL-SD card: the byte goes out as an address in the page FF00
fee = lambda a: W(0x4A39, 0, a)                 # TST.B
fee(0xFEE0); fee(0xFEF0); fee(0xFEE6)
spi = lambda b: fee(0xFF00 + b)
res = lambda: W(0x1039, 0, 0xFEE4)              # MOVE.B result,D0
for _ in range(4): spi(0xFF)
fee(0xFEF1)
nl = [0]


def cmd(c, arg, crc=0xFF, want=None):
    for b in (0xFF, 0x40 | c, arg >> 24, arg >> 16 & 255, arg >> 8 & 255, arg & 255, crc): spi(b)
    nl[0] += 1; l = 'w%d' % nl[0]
    W(0x323C, 40)
    label(l); spi(0xFF); res(); W(0x0C00, want if want is not None else 0)
    br(0x57C9, l)                               # DBEQ D1


def token(want, n=2000):
    nl[0] += 1; l = 'w%d' % nl[0]
    W(0x323C, n)
    label(l); spi(0xFF); res(); W(0x0C00, want); br(0x57C9, l)


def read(lba, buf):
    cmd(17, lba); token(0xFE)
    nl[0] += 1; l = 'w%d' % nl[0]
    W(0x207C, *hi(buf)); W(0x323C, 511)
    label(l); spi(0xFF); res(); W(0x10C0); br(0x51C9, l)
    spi(0xFF); spi(0xFF); spi(0xFF)


cmd(0, 0, 0x95, 1); cmd(8, 0x1AA, 0x87, 1)
for _ in range(4): spi(0xFF)
for _ in range(3): cmd(55, 0, want=1); cmd(41, 0x40000000)
cmd(58, 0)
for _ in range(4): spi(0xFF)
read(0x1234, SDBUF)
cmd(24, 0x1777); spi(0xFF); spi(0xFE)
W(0x207C, *hi(SDBUF)); W(0x227C, 0, 0xFF00); W(0x323C, 511)
label('wr'); W(0x7000, 0x1018, 0x4A31, 0x0000); br(0x51C9, 'wr')    # MOVEQ, MOVE.B (A0)+,D0, TST.B (A1,D0.W)
spi(0xFF); spi(0xFF); spi(0xFF); token(0xFF, 20000)
read(0x1777, SDBUF2)
W(0x207C, *hi(SDBUF)); W(0x227C, *hi(SDBUF2)); W(0x323C, 127); W(0x7401)
label('cm'); W(0xB388); br(0x6600, 'bad'); br(0x51C9, 'cm'); W(0x7402)      # CMPM.L; D2: 2 good, 1 bad
label('bad'); W(0x23C2, *hi(MARK))
fee(0xFEF0)
# ---- a picture, the microdrive on, a routine that runs from RAM
W(0x207C, *hi(0x20000)); W(0x323C, 2047)
label('scr'); W(0x20C0, 0x0680, *hi(0x9E3779B1)); br(0x51C9, 'scr')         # MOVE.L D0,(A0)+; ADDI.L
W(0x13FC, 3, *hi(0x18020)); W(0x13FC, 1, *hi(0x18020))
W(0x207C, *hi(RAMCODE)); W(0x43FA, 0); at = len(code) - 1; W(0x323C, 31)    # LEA routine(PC),A1
label('rc'); W(0x20D9); br(0x51C9, 'rc')
br(0x6000, 'main')
code[at] = here() - (0x400 + 2 * at)
for _ in range(24):
    n, m = R.randrange(8), R.randrange(8)
    W(R.choice([0xD180, 0xC140, 0xE198, 0xE098, 0x4840]) | m)
W(0x5279, *hi(MARK + 4), 0x4E75)
while len(code) % 2: W(0x4E71)
for _ in range(40): W(0x4E71)

label('main')
for k in range(700):
    n, m, a = R.randrange(8), R.randrange(8), addr()
    k = R.randrange(100)
    if k < 34:                                  # one operand in memory, bytes at any address
        ops = [0x1039, 0x3039, 0x2039, 0xD039, 0xD079, 0xD0B9, 0xD139, 0xD179, 0xD1B9, 0xB139, 0xB179, 0xB1B9, 0x8139, 0xC0B9, 0x9139, 0xB0B9]
        op = R.choice(ops)
        W(op | n << 9, *hi(a + (R.randrange(2) if op & 0xF000 != 0x3000 and op & 0xF000 != 0x2000 and op & 0xC0 == 0 else 0)))
    elif k < 54:
        op = R.choice([0x13C0, 0x33C0, 0x23C0, 0x33C0, 0x23C0])
        W(op | n, *hi(a + (R.randrange(2) if op == 0x13C0 else 0)))
    elif k < 58: W(R.choice([0x4239, 0x4639, 0x4439, 0x4AF9]), *hi(a + R.randrange(2)))
    elif k < 66:                                # long words in a row, the read cache's case
        W(0x207C, *hi(a)); W(0x227C, *hi(addr()))
        for _ in range(R.randrange(1, 5)): W(0x22D8)
    elif k < 70: W(0x48E7, 0xFFFE); W(0x4CDF, 0x7FFF)
    elif k < 78: W(R.choice([0xC0C0, 0xC1C0]) | n << 9 | m)
    elif k < 80: W(0x80FC | n << 9, R.randrange(1, 65536))
    elif k < 85: W(0xE000 | n << 9 | R.randrange(2) << 8 | R.randrange(3) << 6 | R.randrange(8) << 3 | m)
    elif k < 88: W(R.choice([0xC100, 0x8100, 0xD180, 0x9180, 0xC140]) | n << 9 | m)
    elif k < 89: W(0x4EB9, *hi(RAMCODE))
    elif k < 91: W(0x203C | n << 9, *hi(R.getrandbits(32)))
    elif k < 92:                                # ROM, and a write there: the shadow RAM must not take it
        W(0x2039 | n << 9, 0, R.randrange(0, 0xC000) // 2 * 2); a = R.randrange(0xA000, 0xBFFC) // 2 * 2
        W(0x33C0 | m, 0, a); W(0x3039 | n << 9, 0, a)
    elif k < 95: W(0x13FC, R.choice([0xE, 0xC, 0x8 | R.randrange(16)]), *hi(0x18003)); W(0x1039 | n << 9, *hi(0x18020))
    elif k < 96:                                # the microdrive's select bit, then its bytes
        W(0x13FC, 3, *hi(0x18020)); W(0x13FC, 1, *hi(0x18020))
    elif k < 98: W(0x1039 | n << 9, *hi(0x18022)); W(0x1039 | m << 9, *hi(0x18023)); W(0x3039 | n << 9, *hi(0x18020))
    elif k < 99: W(0x2039 | n << 9, *hi(0x18000)); W(0x13FC, R.choice([0, 8, 8, 0x80, 2]), *hi(0x18063))      # screen mode
    else: W(0x13FC, 0xE0 | R.randrange(32), *hi(0x18021)); W(0x1039 | n << 9, *hi(R.choice([0x1BF9C, 0x1BF9D, 0x1BFBC, 0x1BFBE])))
W(0x46FC, 0x2000)
W(0x52B9, *hi(MARK + 8)); W(0x4EF9, *hi(lab['main']))                         # rounds
label('irq'); W(0x4A79, *hi(0x18020)); W(0x13FC, 0xFF, *hi(0x18021)); W(0x4E73)
for at, n in fix: code[at] = (lab[n] - (0x400 + 2 * at)) & 0xFFFF
label('trap'); W(0x13FC, 9, *hi(MARK + 3)); W(0x60FE)                        # an exception that is no interrupt: the bench fails
vec = [x for v in [0x3F000, 0x400] + [lab['irq'] if 24 <= v < 32 else lab['trap'] for v in range(2, 256)] for x in hi(v)]
rom = vec + code
if len(rom) > 0x4000: sys.exit('ql_machine.py: the program is too long')
rom += [R.getrandbits(16) for _ in range(32768 - len(rom))]
open(out + '/os.hex', 'w').write('\n'.join('%04x' % w for w in rom) + '\n')

# ---- the 8049: scans the keyboard, sums what it reads, pulses COMCTL, answers on COMDATA, now and then an interrupt
i8 = [0x04, 0x10] + [0] * 14
i8 += [0xBC, 0x01, 0xB8, 0x40]                  # 10: MOV R4,#1; MOV R0,#40h
loop = len(i8)
i8 += [0x1A, 0xFC, 0xE7, 0xAC, 0x39,            # INC R2; RL R4; OUTL P1
       0x08, 0x6D, 0x6A, 0xAD,                  # INS A,BUS; ADD A,R5; ADD A,R2; MOV R5,A
       0x18, 0xF8, 0x43, 0x40, 0x53, 0x7F, 0xA8, 0xFD, 0xA0, 0xF0,      # INC R0 inside 40..7F; MOV @R0,A; MOV A,@R0
       0x90, 0x0A, 0xF7, 0xFE, 0xF7, 0xAE,      # MOVX @R0,A; IN A,P2; RLC A; R6 takes the bit
       0xFD, 0x43, 0x0C, 0x3A]                  # OUTL P2: COMDATA, sound; the interrupt lines high
i8 += [0xFA, 0x53, 0x3F, 0x96, 0]; at = len(i8) - 1     # every 64th time: an interrupt of level 5
i8 += [0x23, 0xFB, 0x3A]
i8[at] = len(i8)
i8 += [0x04, loop]
open(out + '/ipc.hex', 'w').write('\n'.join('%02x' % (i8[i] if i < len(i8) else 0) for i in range(2048)) + '\n')
print('ql_machine.py: mode %d seed %d, %d words of 68000 code, %d bytes of 8049 code' % (mode, seed, len(code), len(i8)))
