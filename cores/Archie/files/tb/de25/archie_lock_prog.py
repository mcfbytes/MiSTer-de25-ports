#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The program tb/de25/archie_lock.sh runs on both machines: ARM code of our own, no RISC OS. It sets up MEMC, VIDC and IOC,
# then runs random blocks: arithmetic, loads and stores (physical and mapped), block transfers, swaps, traps,
# FIQ and user mode, timers and interrupts, the cache, palette, latches, the podule and the floppy's status.
# usage: tb/de25/archie_lock_prog.py SEED OUTPUT   (a $readmemh file of the ROM's words)
import random
import sys
R = random.Random(int(sys.argv[1]))
AL, ROM, code = 0xE, 0x03800000, [0] * 64      # words 0-7 vectors, 16-23 what goes into RAM page 0


def imm(v):
    for rot in range(16):
        x = ((v << (2 * rot)) | (v >> (32 - 2 * rot))) & 0xFFFFFFFF
        if x < 256:
            return rot << 8 | x
    raise ValueError(hex(v))


def dp(op, rd, rn, op2, s=0, i=1, c=AL): return c << 28 | i << 25 | op << 21 | s << 20 | rn << 16 | rd << 12 | op2
def emit(*w): code.extend(x & 0xFFFFFFFF for x in w)
def ls(load, rd, rn, off, byte=0, c=AL):
    return c << 28 | 1 << 26 | 1 << 24 | (off >= 0) << 23 | byte << 22 | load << 20 | rn << 16 | rd << 12 | abs(off)
def branch(at, to, link=0, c=AL): return c << 28 | 5 << 25 | link << 24 | ((to - at - 8) >> 2 & 0xFFFFFF)


def li(rd, v):
    first = True
    for sh in range(24, -8, -8):
        b = v & (0xFF << sh)
        if b or (first and sh == 0):
            emit(dp(13, rd, 0, imm(b)) if first else dp(12, rd, rd, imm(b)))
            first = False


MOV, ORR, TEQ, SUB = 13, 12, 9, 2
MOVS_PC_LR, MOV_PC_LR, SUBS_PC_LR_4 = dp(MOV, 15, 0, 14, 1, 0), dp(MOV, 15, 0, 14, 0, 0), dp(SUB, 15, 14, 4, 1)
def here(): return ROM + 4 * len(code)
# TEQP with a zeroed register, and a NOP before a banked register is used
def setmode(m, r=7): emit(dp(MOV, r, 0, 0), dp(TEQ, 15, r, imm(m), 1), dp(MOV, 0, 0, 0, 0, 0))


code[0] = branch(0, ROM + 0x100)
irq = here()
emit(dp(MOV, 13, 0, imm(0x03200000)), dp(ORR, 13, 13, imm(0x7F)), ls(0, 13, 13, 0x14 - 0x7F, 1), ls(1, 13, 13, 0x04 - 0x7F, 1), SUBS_PC_LR_4)
undef = here()
emit(MOV_PC_LR)                                # stays in SVC mode: the way back from user mode
swi = here()
emit(MOVS_PC_LR)
abort = here()
emit(SUBS_PC_LR_4)                             # skips the access that failed
sub = here()
emit(dp(4, 0, 0, imm(17)), dp(1, 1, 1, 0, 0, 0), MOV_PC_LR)
restart = len(code)
emit(0)
start = here()
assert start < ROM + 0x200
code[0] = branch(0, start)
for v, t in ((1, undef), (2, swi), (3, restart * 4 + ROM), (4, abort), (5, abort), (6, irq), (7, undef)):
    code[v] = branch(4 * v, t)
code[restart] = branch(ROM + 4 * restart, start)
setmode(0x0C000003)
MEMC = 0x03600000
def memc(reg, val): li(0, MEMC | reg << 17 | val); emit(ls(0, 0, 0, 0))
memc(7, 0x00C)                                 # 32 KB pages, no DMA yet
li(8, 0x02000000)
def table(phys, logical, prot):                # 32 KB pages: the entry's number and the logical page in the address
    # memc_translator.v: ppn = {a[1], a[2], a[0], a[6:3]}
    a = (phys >> 6 & 1) << 1 | (phys >> 5 & 1) << 2 | (phys >> 4 & 1) | (phys & 15) << 3
    li(0, 0x03800000 | (logical & 0x3FF) << 15 | prot << 8 | a)
    emit(ls(0, 0, 0, 0))
for p in range(128):
    table(p, p if p < 40 else 0x3F0 + (p & 7), 0 if p < 4 else R.randrange(4))
for v in range(8):
    li(0, code[v] if v else branch(0, ROM + 4 * restart))
    emit(ls(0, 0, 8, 4 * v))
for reg, val in ((0, 0x400), (1, 0x400), (2, 0x7F0), (3, 0x100), (4, 0x800), (5, 0x8F0), (6, 0), (4, 0x900), (5, 0x9F0), (7, 0xC0C | R.randrange(4) << 6)):
    memc(reg, val & 0x3FFF if reg == 7 else val & 0x1FFFC)
li(11, 0x03400000)
def vidc(v): li(0, v); emit(ls(0, 0, 11, 0))
for reg, val in ((0x80, 110), (0x84, 6), (0x88, 12), (0x8C, 16), (0x90, 90), (0x94, 98), (0x98, 20), (0xA0, 60), (0xA4, 2), (0xA8, 5), (0xAC, 8), (0xB0, 52), (0xB4, 56), (0xB8, 12), (0xBC, 30)):
    vidc(reg << 24 | val << 14)
vidc(0xC0000100 | R.randrange(8, 40))          # sound frequency
vidc(0xE0000000 | R.choice((0x00, 0x0C, 0x08, 0x04, 0x05, 0x0E, 0x0B)))
for i in range(20):
    vidc(i << 26 | R.randrange(1 << 13))
for i in range(8):
    vidc((0x60 + 4 * i) << 24 | R.randrange(1, 8))
li(10, 0x03200000)
def ioc(off, v): emit(dp(MOV, 0, 0, imm(v)), ls(0, 0, 10, off, 1))
for t in range(4):
    ioc(0x40 + 16 * t, R.randrange(256)); ioc(0x44 + 16 * t, R.randrange(2, 9)); ioc(0x48 + 16 * t, 0)
ioc(0x18, 0x68); ioc(0x28, 0x80); ioc(0x38, 0)
li(9, 0x00010000)
li(12, ROM + 0x400)
li(13, 0x02060000)
for r in range(8):
    li(r, R.getrandbits(32))
def mcr(crn, rd): emit(0xEE000F10 | crn << 16 | rd << 12)
li(0, 0xFFFFFFFF)
mcr(3, 0); mcr(4, 0); mcr(1, 0)                # the ARM's cache registers; in_cachable_mem() is 0, so it never holds anything
li(0, 1); mcr(2, 0)
setmode(0x00000003, 0)
loop = here()


def op():
    k, rd, rn, rm, rs = R.random(), R.randrange(8), R.randrange(8), R.randrange(8), R.randrange(8)
    c = R.choice((AL, AL, AL, R.randrange(14)))
    if k < .40:
        o = R.randrange(16); s = 1 if 8 <= o < 12 else R.randrange(2)
        shift = rs << 8 | R.randrange(4) << 5 | 0x10 if R.random() < .3 else R.randrange(32) << 7 | R.randrange(4) << 5
        emit(dp(o, 0 if 8 <= o < 12 else rd, rn, shift | rm, s, 0, c))
    elif k < .52:
        o = R.randrange(16); s = 1 if 8 <= o < 12 else R.randrange(2)
        emit(dp(o, 0 if 8 <= o < 12 else rd, rn, R.randrange(4096), s, 1, c))
    elif k < .55:
        rm = (rd + 1 + R.randrange(7)) % 8
        emit(c << 28 | R.randrange(4) << 20 | rd << 16 | rn << 12 | rs << 8 | 0x90 | rm)
    elif k < .72:
        b = R.randrange(2); off = R.randrange(0x100, 0x1000)
        emit(ls(R.randrange(2), rd, 8, off if b else off & ~3, b, c))
    elif k < .75:
        emit(ls(1, rd, 12, R.randrange(0x400) * 4, 0, c))
    elif k < .80:                               # mapped logical memory: MEMC never answers an access it refuses
        emit(ls(R.randrange(2), rd, 9, R.randrange(1024) * 4, 0, c))
        if R.random() < .3:
            li(6, 2 * 32768 + R.randrange(38 * 8192) * 4); emit(ls(R.randrange(2), rd, 6, 0))
    elif k < .85:
        li(7, 0x02000400 + 4 * R.randrange(0x800))
        lst = R.randrange(1, 128)
        emit(c << 28 | 4 << 25 | R.randrange(2) << 24 | R.randrange(2) << 23 | R.randrange(2) << 21 | R.randrange(2) << 20 | 7 << 16 | lst)
    elif k < .86:
        li(7, 0x02000400 + 4 * R.randrange(0x800))
        emit(c << 28 | 1 << 24 | R.randrange(2) << 22 | 7 << 16 | R.randrange(7) << 12 | 0x90 | rm % 7)
    elif k < .87:
        emit(c << 28 | 0xF << 24 | R.getrandbits(24))
    elif k < .88:
        emit(branch(here(), sub, 1))
    elif k < .91:
        n = R.randrange(1, 4)
        emit(branch(here(), here() + 4 + 4 * n, 0, c))
        for _ in range(n):
            emit(dp(R.choice((0, 1, 2, 4, 12, 14)), rd, rn, rm, R.randrange(2), 0))
    elif k < .94:                               # IOC: timers latched, loaded and read; the masks stay
        a = R.choice([0x10, 0x20, 0x24] + [0x40 + 4 * i for i in range(16)])
        if a < 0x40 or R.random() < .5:
            emit(ls(1, rd, 10, a, 1))
        elif a & 0xC == 4:                      # a latch near 0 would leave no time beside the interrupts
            ioc(a, R.randrange(2, 9))
        else:
            emit(ls(0, rd, 10, a, 1))
        if R.random() < .2:
            emit(ls(0, rd, 10, 0x04, 1))        # a byte to the keyboard
        if R.random() < .1:
            emit(ls(0, rd, 10, 0x00, 1))        # the I2C lines
    elif k < .96:
        vidc(R.randrange(20) << 26 | R.randrange(1 << 13))
    elif k < .965:
        r = R.randrange(4); memc(r, R.randrange(0x400) & ~3 if r != 2 else 0x400 + (R.randrange(0x400) & ~3))
    elif k < .97:
        memc(4, 0x800); memc(5, 0x800 + 4 * R.randrange(8, 64)); memc(6, 0)
    elif k < .975:
        p = R.randrange(40, 128); table(p, R.randrange(0x3F0, 0x400), R.randrange(4))
    elif k < .9765:                             # flush the cache, or turn it on or off for a while
        if R.random() < .4: mcr(1, 0)
        else: li(0, R.choice((0, 1, 1))); mcr(2, 0)
    elif k < .985:                              # the podule: IDE registers, its ROM and page; the floppy's registers
        li(6, 0x03240000 + (R.choice((0x2800 + 4 * R.randrange(8), 4 * R.randrange(0x800), 0x2000))))
        emit(ls(R.randrange(2), rd, 6, 0))
        li(6, 0x03210000 + 4 * R.randrange(4)); emit(ls(1, rd, 6, 0, 1))
    elif k < .99:                               # the latches: read the joysticks, write the drive latch
        li(6, 0x03350000 + R.choice((0x40, 0x18, 0x78, 0x7C))); emit(ls(1, rd, 6, 0, 1))
        li(6, 0x03350018); emit(ls(0, rd, 6, 0, 1))
    elif k < .995:                              # FIQ mode's own registers
        setmode(0x0C000001)
        for r in range(8, 14):
            emit(dp(4, r, r, rn, 0, 0))
        emit(dp(1, rd, 8, 12, 0, 0))
        setmode(0x00000003)
    else:                                       # user mode, back by an undefined instruction
        setmode(0x00000000)
        for _ in range(4):
            emit(ls(R.randrange(2), rd, 9, R.randrange(1024) * 4), dp(4, rd, rd, rn, 0, 0))
        emit(ls(1, rd, 8, 0x400))               # physical memory can be read from here
        emit(0xEE000100)                        # a coprocessor that is not there: undefined
        setmode(0x00000003)


while len(code) < 40000:
    op()
emit(branch(here(), loop))
with open(sys.argv[2], 'w') as fh:
    fh.write('\n'.join('%08x' % w for w in code) + '\n')
