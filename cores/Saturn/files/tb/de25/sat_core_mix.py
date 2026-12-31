#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_core_mix.py OUT.hex [seed]: sat_core.sh's second program: both SH-2s run random loads and stores of every size over work RAM,
# VDP1's and VDP2's VRAM while the SCU's DMAs and the SH-2's DMAC copy between them. The bench checks each word on the bus
import random, sys
from sat_core_prog import Asm, NOP, RTS, addr, add, dt, imm, mov, movb_st, movl_ld, movl_st, movw_st, cmpeq
RUN = 0x06004000
ROUNDS = 24
# base, whether the CPU may read it
AREAS = [(0x06010000, 1), (0x26010000, 1), (0x06090000, 1), (0x26090000, 1), (0x00210000, 1), (0x20210000, 1), (0x05C10000, 1), (0x05E10000, 1), (0x25E50000, 1)]
WEIGHT = [6, 3, 4, 3, 3, 2, 1, 3, 2]
# source, destination, address step, bytes
SCU = [(0x06010000, 0x05E10000, 0x101, 0x800), (0x06090404, 0x05E50000, 0x101, 0x6F4), (0x05C10000, 0x06011002, 0x102, 0x3FC), (0x06011000, 0x05C10800, 0x101, 0x600),
       (0x06010C00, 0x05E10802, 0x101, 0x7FE), (0x05E10000, 0x06091800, 0x102, 0x200), (0x060903FC, 0x05E51000, 0x101, 0xC08)]
DMAC = [(0x00210000, 0x06092000, 0x5A11, 0x100), (0x06010000, 0x05E11000, 0x5A11, 0x100), (0x06090000, 0x00211000, 0x5A11, 0x80), (0x06010000, 0x06093000, 0x5E11, 0x100),
        (0x06090800, 0x05E51800, 0x5E11, 0x80)]
# the DMAC's other channel copies what nobody else touches, and so does the SCU at times: the bench compares the copy with its
# source after every round. Longword, word, 16 bytes and byte; a cycle at a time and in bursts
HS, LS = 0x060A0000, 0x00220000
STILL = [(HS, 0x060B0000, 0x5A01, 0x100), (HS, 0x05E60000, 0x5601, 0x200), (LS, 0x060B1000, 0x5A01, 0x100), (LS, 0x05E61000, 0x5601, 0x200),
         (HS, 0x00230000, 0x5E01, 0x100), (HS, 0x05E62000, 0x5A11, 0x100), (LS, 0x05E64000, 0x5E11, 0x100)]
SCU += [(HS, 0x05E63000, 0x101, 0x400), (HS, 0x060B2000, 0x102, 0x400)][:1]
def block(b, r, n):
    ptr = {}
    for p in range(1, 7):
        i = r.choices(range(len(AREAS)), WEIGHT)[0]; o = r.randrange(0, 0x2000, 4)
        if r.random() < 0.5: i = r.choice([0, 1, 2, 3]); o &= 0x3FC                       # one row for several pointers
        b.lit(p, AREAS[i][0] + o); b.op(addr(14, p)); ptr[p] = 0
    for _ in range(n):
        p = r.randrange(1, 7); d = r.choice([0, 8, 9, 10, 11]); k = r.random()
        if k < 0.18: v = r.choice([1, 2, 4, 8, 12, 16, 28]); b.op(add(v, p)); ptr[p] += v; continue
        if k < 0.30: b.op(add(r.randrange(1, 120), d)); continue
        if k < 0.36: b.op(0x6008 | d << 8 | r.choice([8, 9, 10, 11]) << 4); continue           # swap.b
        size = r.choice([0, 1, 2, 2, 2]);
        while ptr[p] & (1 << size) - 1: size -= 1
        store = r.random() < 0.55
        if size == 2 and r.random() < 0.6:
            q = r.randrange(16)
            for j in range(r.choice([1, 1, 2, 4])): b.op((0x1000 | p << 8 | d << 4 if store else 0x5000 | d << 8 | p << 4) | (q + j & 15))
        elif store: b.op(0x2000 | p << 8 | d << 4 | size)
        else: b.op(0x6000 | d << 8 | p << 4 | size)
def build(seed):
    r = random.Random(seed)
    a = Asm(0)
    for _ in range(2): a.op(0); a.op(0x0200); a.op(0x0600); a.op(0x3FF0)
    while a.pc() < 0x200: a.op(0x0600); a.op(0x4000)
    for ad, v in ((0xFFFFFFE0, 0xA55A03F1), (0xFFFFFFE4, 0xA55A00FC), (0xFFFFFFE8, 0xA55A5555), (0xFFFFFFEC, 0xA55A0078), (0xFFFFFFF0, 0xA55A0008), (0xFFFFFFF8, 0xA55A0036)):
        a.lit(1, ad); a.lit(0, v); a.op(movl_st(0, 1))
    a.lit(1, 0xFFFF8446); a.op(imm(0, 0)); a.op(movw_st(0, 1))
    a.lit(1, 0xFFFFFFE0); a.op(movl_ld(1, 0)); a.op(0x4028); a.op(0x4011); a.br(0x8900, 'master', 8)      # shll16, cmp/pz: BCR1's MASTER
    a.lit(1, 0xFFFFFE92); a.op(imm(0x11, 0)); a.op(movb_st(0, 1)); a.lit(1, 0x2600F000); a.lit(2, 0x5A7A12C3)
    a.L('hold'); a.op(movl_ld(1, 0)); a.op(cmpeq(2, 0)); a.br(0x8B00, 'hold', 8)
    a.lit(1, RUN + 4); a.op(0x402B | 1 << 8); a.op(NOP)
    a.L('master'); a.lit(1, 0xFFFFFE92); a.op(imm(0x11, 0)); a.op(movb_st(0, 1))
    a.lit(1, 0x20000400); a.lit(2, RUN | 0x20000000); a.lit(3, 'LONGS'); mark = len(a.lits) - 1
    a.L('copy'); a.op(movl_ld(1, 0)); a.op(movl_st(0, 2)); a.op(add(4, 1)); a.op(add(4, 2)); a.op(dt(3)); a.br(0x8B00, 'copy', 8)
    a.lit(1, 0x2600F000); a.lit(2, 0x5A7A12C3); a.op(movl_st(2, 1))
    a.lit(1, RUN); a.op(0x402B | 1 << 8); a.op(NOP)
    b = Asm(RUN)
    b.br(0xA000, 'm', 12); b.op(NOP); b.br(0xA000, 's0', 12); b.op(NOP); b.L('s0'); b.lit(1, 's'); b.op(0x402B | 1 << 8); b.op(NOP); b.pool()
    def pool(n):
        b.br(0xA000, n, 12); b.op(NOP); b.pool(); b.L(n)
    # the master: the picture, then rounds. The bench lets both CPUs go
    b.L('m'); b.lit(15, 0x06003F00)
    b.lit(1, 0x25F80000)
    for off, v in ((0x10, 0x044E), (0x12, 0xEEEE), (0x14, 0xEEEE), (0x16, 0xEEEE), (0x18, 0xEEEE), (0x1A, 0xEEEE), (0x1C, 0xEEEE), (0x1E, 0xEEEE), (0x0E, 0x0300),
                   (0x28, 0x0010), (0x30, 0x8000), (0x20, 0x0001), (0x00, 0x80C3)):
        b.op(imm(off, 0)); b.op(addr(1, 0)); b.lit(2, v); b.op(movw_st(2, 0))
    b.lit(1, 0xFFFFFFB0); b.op(imm(1, 0)); b.op(movl_st(0, 1))                                                       # DMAOR
    for k, base in enumerate((HS, LS)):
        b.lit(1, base); b.lit(0, 0x13579BDF + k); b.lit(2, 0x9E3779B1); b.lit(3, 0x100); b.L('f%d' % k); b.op(movl_st(0, 1)); b.op(addr(2, 0)); b.op(add(4, 1)); b.op(dt(3)); b.br(0x8B00, 'f%d' % k, 8)
    b.op(imm(0, 14)); b.op(imm(ROUNDS, 13)); pool('m0'); b.L('round')
    def st(off, v): b.op(imm(off, 0)); b.op(addr(1, 0)); b.lit(2, v); b.op(movl_st(2, 0))
    for i, (src, dst, step, n) in enumerate(SCU):
        b.lit(1, 0x25FE0000); st(0, src); st(4, dst); st(8, n); st(12, step); st(20, 7); st(16, 0x101)
        block(b, r, 70)
        if i < len(DMAC):
            s, d, c, n = DMAC[i]; b.lit(1, 0xFFFFFF80); b.op(movl_ld(1, 0)); b.lit(1, 0xFFFFFF8C); b.op(movl_ld(1, 0)); b.op(imm(0, 0)); b.op(movl_st(0, 1))
            for ad, v in ((0xFFFFFF80, s), (0xFFFFFF84, d), (0xFFFFFF88, n), (0xFFFFFF8C, c)): b.lit(1, ad); b.lit(0, v); b.op(movl_st(0, 1))
        pool('p%d' % i)
        if i < len(STILL):
            s, d, c, n = STILL[i]; b.lit(1, 0xFFFFFF9C); b.op(movl_ld(1, 0)); b.op(imm(0, 0)); b.op(movl_st(0, 1))
            for ad, v in ((0xFFFFFF90, s), (0xFFFFFF94, d), (0xFFFFFF98, n), (0xFFFFFF9C, c)): b.lit(1, ad); b.lit(0, v); b.op(movl_st(0, 1))
        block(b, r, 70)
        b.lit(1, 0x25FE007C); b.lit(2, 0x3333); b.lit(3, 6000); b.L('w%d' % i); b.op(movl_ld(1, 0)); b.op(0x2008 | 2 << 4); b.br(0x8900, 'd%d' % i, 8)
        b.op(dt(3)); b.br(0x8B00, 'w%d' % i, 8); b.L('d%d' % i)
        if i < len(DMAC):
            b.lit(1, 0xFFFFFF8C); b.lit(3, 20000); b.L('y%d' % i); b.op(movl_ld(1, 0)); b.op(0xC802); b.br(0x8B00, 'z%d' % i, 8); b.op(dt(3)); b.br(0x8B00, 'y%d' % i, 8); b.L('z%d' % i)
        pool('q%d' % i)
        if i < len(STILL):
            b.lit(1, 0xFFFFFF9C); b.lit(3, 30000); b.L('Y%d' % i); b.op(movl_ld(1, 0)); b.op(0xC802); b.br(0x8B00, 'Z%d' % i, 8); b.op(dt(3)); b.br(0x8B00, 'Y%d' % i, 8); b.L('Z%d' % i)
            pool('Q%d' % i)
    b.lit(1, 0xFFFFFE92); b.op(imm(0x11, 0)); b.op(movb_st(0, 1)); b.lit(0, 0x3FC); b.op(add(76, 14)); b.op(0x2009 | 14 << 8)    # and r0,r14
    b.lit(1, 0x202FF000); b.lit(0, 0xC001); b.op(movw_st(0, 1))
    b.lit(1, 'round'); b.op(dt(13)); b.br(0x8900, 'end', 8); b.op(0x402B | 1 << 8); b.op(NOP)
    b.L('end'); b.lit(1, 0x202FF000); b.lit(0, 0xD00E); b.op(movw_st(0, 1)); b.L('stop'); b.br(0xA000, 'stop', 12); b.op(NOP); b.pool()
    b.L('s'); b.lit(15, 0x06003000); b.op(imm(0, 14)); b.L('sr')
    for i in range(6): block(b, r, 90); pool('u%d' % i)
    b.lit(1, 0xFFFFFE92); b.op(imm(0x11, 0)); b.op(movb_st(0, 1)); b.lit(0, 0x3FC); b.op(add(52, 14)); b.op(0x2009 | 14 << 8)
    b.lit(1, 'sr'); b.op(0x402B | 1 << 8); b.op(NOP); b.pool()
    body = b.done(); body += [NOP] * (len(body) & 1)
    a.lits[mark] = (a.lits[mark][0], a.lits[mark][1], len(body) // 2); a.pool(); head = a.done(); assert len(head) <= 0x200, len(head)
    assert RUN + 2 * len(body) < 0x0600F000, hex(len(body))
    return head + [0] * (0x200 - len(head)) + body
if __name__ == '__main__':
    open(sys.argv[1], 'w').write('\n'.join('%04x' % (w & 0xFFFF) for w in build(int(sys.argv[2]) if len(sys.argv) > 2 else 1)) + '\n')
