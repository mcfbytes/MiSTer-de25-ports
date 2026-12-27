#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A ROM image of our own for tb/de25/bk_machine.sh: a random PDP-11 program instead of rtl/bios.mif.
usage: bk_prog.py SEED 10|11 OUT.hex    (65,536 words for 0xE0000-0xFFFFF of memory.sv's map; 10 or 11: the model)
Every instruction gets its registers just before it and they are written out after it, so a wrong result reaches the bus.
"""
import random, sys

seed, model, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
R = random.Random(seed * 100 + model)
CODE = 0x8000 if model == 10 else 0xC000        # the model's 8 KB BIOS window
VEC, PT, DATA, RAMC, LOG, CNT = 0o4, 0x0680, 0x0800, 0x2000, 0x0640, 0x0600     # low RAM; the stack is 0x400-0x5FF
HAND = 0x0300
ROM = [R.randrange(65536) for _ in range(65536)]


def w16(v): return v & 0xFFFF


class Asm:
    def __init__(self, org): self.org, self.w = org, []
    def pc(self): return self.org + 2 * len(self.w)
    def e(self, *v): self.w += [w16(x) for x in v]
    def movi(self, v, r): self.e(0o012700 | r, v)
    def movia(self, v, a): self.e(0o012737, v, a)
    def dump(self, r): self.e(0o010037 | r << 6, LOG + 2 * r)


def dptr(byte): return DATA + R.randrange(0x40, 0x3C0) * 2 + (R.randrange(2) if byte else 0)
def pptr(): return PT + 2 * R.randrange(4, 60)


def operand(a, regs, byte, dst, only=None):
    """picks a mode and a register; returns (the six bits, the extra word maker or None)"""
    mode = R.randrange(8) if only is None else R.choice(only)
    if R.randrange(5) == 0 and mode in (2, 3, 6, 7) and not (dst and mode == 2):
        t = dptr(byte) if mode in (3, 6) else pptr() if mode == 7 else R.randrange(65536)
        return mode << 3 | 7, (lambda at: t) if mode in (2, 3) else (lambda at: t - at - 2)
    r = regs.pop()
    if mode == 0: v = R.choice([R.randrange(65536), 0, 1, 0x7FFF, 0x8000, 0xFFFF, 0x00FF, 0x0080])
    elif mode in (1, 2, 4): v = dptr(byte)
    elif mode in (3, 5): v = pptr()
    else: v = R.randrange(65536)
    a.movi(v, r)
    if mode < 6: return mode << 3 | r, None
    t = dptr(byte) if mode == 6 else pptr()
    return mode << 3 | r, lambda at: t - v


def put(a, op, extras):
    a.e(op)
    for x in extras:
        if x: a.e(x(a.pc()))


def t_double(a):
    regs = R.sample(range(6), 2); used = list(regs)
    op = R.choice([1, 2, 3, 4, 5, 6, 0o16, 0o11, 0o12, 0o13, 0o14, 0o15]); byte = 9 <= op <= 13
    s, x = operand(a, regs, byte, False); d, y = operand(a, regs, byte, True)
    if R.randrange(2): a.e(0o000240 | R.randrange(32))           # set or clear condition codes first
    put(a, op << 12 | s << 6 | d, (x, y))
    for r in used: a.dump(r)


def t_single(a):
    regs = [R.randrange(6)]; used = list(regs)
    op, byte = R.choice([(0o50, 0), (0o51, 0), (0o52, 0), (0o53, 0), (0o54, 0), (0o55, 0), (0o56, 0), (0o57, 0), (0o60, 0), (0o61, 0), (0o62, 0),
                         (0o63, 0), (0o67, 0), (0o3, 0)] + [(k, 1) for k in (0o50, 0o51, 0o52, 0o53, 0o54, 0o55, 0o56, 0o57, 0o60, 0o61, 0o62, 0o63, 0o64, 0o67)])
    d, y = operand(a, regs, byte, True)
    a.e(0o000240 | R.randrange(32))
    put(a, byte << 15 | op << 6 | d, (y,))
    for r in used: a.dump(r)


def t_xor(a):
    regs = R.sample(range(6), 2); used = list(regs); s = regs.pop()
    a.movi(R.randrange(65536), s); d, y = operand(a, regs, False, True)
    put(a, 0o074000 | s << 6 | d, (y,))
    for r in used: a.dump(r)


def t_branch(a):
    r = R.randrange(6)
    a.movi(R.randrange(65536), r); a.e(0o000240 | R.randrange(32))
    b = R.choice([0o000400, 0o001000, 0o001400, 0o002000, 0o002400, 0o003000, 0o003400, 0o100000, 0o100400, 0o101000, 0o101400, 0o102000, 0o102400, 0o103000, 0o103400])
    a.e(b | 1, 0o005200 | r); a.dump(r)


def t_sob(a):
    r, q = R.sample(range(6), 2)
    a.movi(R.randrange(1, 9), r); a.e(0o060000 | r << 6 | q, 0o077000 | r << 6 | 2); a.dump(q)


def t_stack(a):
    r, q = R.sample(range(6), 2)
    a.movi(R.randrange(65536), r)
    a.e(0o010046 | r << 6, 0o112646 if R.randrange(2) else 0o012646, 0o016600 | q, 0, 0o005726); a.dump(q)


def t_jump(a):
    r, l = R.sample(range(6), 2); k = R.randrange(6)
    if k == 0:                                            # JSR and RTS through a link register
        a.movi(0x5A5A, l); a.e(0o004067 | l << 6, 4, 0o000240, 0o000402); a.dump(l); a.e(0o000200 | l)
        # the subroutine's RTS returns to the NOP; the branch then skips its two words and RTS
        a.w[-5:] = [0o000240, 0o000403] + a.w[-3:]
    elif k == 1: a.movi(a.pc() + 10, r); a.e(0o000110 | r, 0o005337, CNT + 30)      # JMP (R): DEC skipped
    elif k == 2: a.movi(a.pc() + 8 - 0x100, r); a.e(0o000160 | r, 0x100 + 2, 0o005237); a.w[-1] = 0o000240
    elif k == 3: a.e(0o000167, 4, 0o005337, CNT + 30)
    elif k == 4:                                          # MARK, run from the stack
        a.movi(0x1234, 5); a.e(0o010546, 0o012746, 0x1111, 0o012746, 0x2222, 0o012746, 0o006402, 0o010605, 0o004767, 2, 0o000401, 0o000205); a.dump(5)
    else: a.e(0o000100 | r)                               # JMP R: a trap


def t_trap(a):
    a.e(R.choice([0o104000 | R.randrange(256), 0o104400 | R.randrange(256), 3, 4, 0o000007, 0o070000 | R.randrange(2048), 0o075000 | R.randrange(512),
                  0o076000 | R.randrange(512), 0o170000 | R.randrange(4096), 0o106500 | R.randrange(64)]))
    a.dump(R.randrange(6))


def t_psw(a):
    k = R.randrange(3)
    if k == 0: a.e(0o106427, R.choice([0, 0, 0, 0o340, 0o200]) | R.randrange(16))
    elif k == 1: a.e(0o106737, LOG + 14)
    else:                                                 # one instruction under the T bit; the handler of 14 clears it
        r = R.randrange(6); a.e(0o012746, 0o20 | R.randrange(16), 0o010746, 0o062716, 6, 0o000002, 0o005200 | r); a.dump(r)


def t_io(a):
    r = R.randrange(6); k = R.randrange(12)
    v = R.randrange(65536)
    if k == 0: a.movia(v, R.choice([0o177706, 0o177712])); a.e(0o013700 | r, R.choice([0o177706, 0o177710, 0o177712]))
    elif k == 1: a.movia(R.choice([0, 0o100]), 0o177660); a.e(0o013700 | r, R.choice([0o177660, 0o177662]))
    elif k == 2: a.movia(v, 0o177662); a.e(0o013700 | r, 0o177662)
    elif k == 3: a.movia(v, 0o177664); a.e(0o005237 | R.choice([0, 0o100]), 0o177664, 0o000240, 0o013700 | r, 0o177664)
    elif k == 4: a.movia(v & 0xF7FF, 0o177716); a.e(0o013700 | r, 0o177716)
    elif k == 5 and model == 11:                          # pages; 6 is left out, it is the low RAM once more
        p, q = R.choice([0, 1, 2, 3, 4, 5, 7]), R.choice([0, 1, 2, 3, 4, 5, 7])
        a.movia(0o4000 | p << 12 | q << 8 | R.choice([0, 0, 0, 1, 2, 8, 16]), 0o177716); a.e(0o013700 | r, 0o177716)
    elif k in (6, 7): a.movia(v, 0o177714); a.e(0o112737, v >> 3, 0o177714 + R.randrange(2), 0o013700 | r, 0o177714)
    elif k == 8:
        v &= 0o1777
        a.movia(v if v != 6 else 5, 0o177130); a.e(0o013700 | r, R.choice([0o177130, 0o177132]))
    elif k == 9: a.e(0o013700 | r, R.choice([0o177700, 0o177702, 0o177704, 0o177740, 0o177750, 0o177756, 0o177620, 0o177640, 0o177656, 0o177600]))
    elif k == 10: a.movia(v, R.choice([0o177742, 0o177744, 0o177746, 0o177750, 0o177630, 0o177634])); a.e(0o013700 | r, R.choice([0o177742, 0o177746, 0o177630]))
    else: a.e(0o000005)                                   # RESET
    a.dump(r)


def t_far(a):                                             # the windows above the low RAM, ROM included: words, bytes, read-modify-write
    r, q = R.sample(range(6), 2)
    for _ in range(R.randrange(1, 4)):
        t = R.randrange(0x4000, 0xFE00) & ~1; k = R.randrange(4)
        if k == 0: a.movia(R.randrange(65536), t)
        elif k == 1: a.e(0o112737, R.randrange(256), t + R.randrange(2))
        elif k == 2: a.e(0o005237, t, 0o000240)          # the VM1 has fetched on when a read-modify-write times out: the trap returns a word late
        a.e(0o013700 | r, t); a.dump(r)


def t_mode(a):                                            # A16M / SMK512 modes: only from RAM, the BIOS window goes away
    a.movia(6, 0o177130); a.movia(R.randrange(8) << 4 | R.randrange(16) | R.choice([0, 0o2000]), 0o177130)
    for _ in range(R.randrange(2, 6)): t_far(a)
    a.movia(6, 0o177130); a.movia(0o160 if model == 10 else 0o140, 0o177130)


KINDS = [t_double] * 12 + [t_single] * 8 + [t_xor, t_branch, t_branch, t_branch, t_sob, t_stack, t_jump, t_jump, t_trap, t_trap, t_psw, t_psw] + [t_io] * 5 + [t_far] * 4

m = Asm(CODE)
m.movi(0x05F0, 6); m.e(0o106427, 0o340)
hand = Asm(HAND); vecs = {}
for i, v in enumerate((0o4, 0o10, 0o14, 0o20, 0o24, 0o30, 0o34, 0o60, 0o100, 0o274)):
    vecs[v] = hand.pc()
    if v == 0o14: hand.e(0o042766, 0o20, 2)
    if v in (0o60, 0o274): hand.e(0o013737, 0o177662, LOG + 16)
    hand.e(0o005237, CNT + 2 * i, 2)
for v, h in vecs.items(): m.movia(h, v); m.movia(0o340 if v in (0o60, 0o100, 0o274) else 0, v + 2)
for i, x in enumerate(hand.w): m.movia(x, HAND + 2 * i)
for i in range(16): m.movia(0, CNT + 2 * i)
m.movi(DATA, 0); m.movi(0x180, 1); m.e(0o010020, 0o060120, 0o077103)              # MOV R0,(R0)+ / ADD R1,(R0)+ / SOB
start = m.pc()
m.movi(0x05F0, 6); m.e(0o005237, CNT + 28)                                         # the loop counter
m.movia(0, 0o177660); m.movia(0, 0o177662)
for i in range(64):
    if i % 4 == 0 or i < 8: m.movia(dptr(False), PT + 2 * i)
    else: m.e(0o012737, dptr(True), PT + 2 * i)
while len(m.w) < 1700:
    if R.randrange(6) == 0:
        b = Asm(RAMC)
        for _ in range(R.randrange(3, 9)): R.choice(KINDS + [t_mode] * 6)(b)
        b.e(0o000207)
        s = m.pc() + 24
        m.movi(s, 0); m.movi(RAMC, 1); m.movi(len(b.w), 2)
        m.e(0o012021, 0o077202, 0o004737, RAMC, 0o000137, s + 2 * len(b.w))
        assert m.pc() == s; m.e(*b.w)
    else: R.choice(KINDS)(m)
m.e(0o000137, start)
assert len(m.w) <= 4096


def rom(at, words):
    for i, x in enumerate(words): ROM[(at - 0xE0000) // 2 + i] = x


rom(0xF4000 if model == 10 else 0xF0000, m.w)
# HALT, the STOP key and double errors take their vectors from 160002, 160006 and 160012: every ROM that can stand at 160000
for at in (0xEA000, 0xF2000, 0xFA000, 0xFC000, 0xFD000, 0xFE000):
    for o in (0o2, 0o6, 0o12): rom(at + o, [vecs[0o4], 0o340])
for at in (0xFC900, 0xFDD00): rom(at, [0o000137, CODE])   # the A16M's and the SMK512's cold start
open(out, 'w').write('\n'.join('%04X' % x for x in ROM) + '\n')
print('bk_prog: seed %d, BK00%d, %d words of program' % (seed, model, len(m.w)))
