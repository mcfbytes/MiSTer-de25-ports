#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_core_prog.py OUT.hex: sat_core.sh's SH-2 program (written here, no part of a real BIOS) as 16-bit words. It writes and
# reads back every memory, changes the clock and does it again (de25/NOTES.md, "Checks")
import sys
class Asm:
    def __init__(s, org): s.org, s.w, s.lab, s.fix, s.lits = org, [], {}, [], []
    def pc(s): return s.org + 2 * len(s.w)
    def L(s, n): s.lab[n] = s.pc()
    def op(s, v): s.w.append(v)
    def br(s, base, n, bits): s.fix.append((len(s.w), base, n, bits)); s.w.append(0)
    def lit(s, r, v): s.lits.append((len(s.w), r, v)); s.w.append(0)              # mov.l @(d,PC),Rr
    def pool(s):
        if len(s.w) & 1: s.op(0x0009)
        at = {}
        for i, r, v in s.lits:
            if v not in at:
                at[v] = len(s.w); s.fix.append((len(s.w), None, v, 32)); s.w += [0, 0]
            pc = (s.org + 2 * i + 4) & ~3; d = (s.org + 2 * at[v] - pc) // 4
            assert 0 <= d < 256; s.w[i] = 0xD000 | r << 8 | d
        s.lits = []
    def done(s):
        for i, base, n, bits in s.fix:
            v = s.lab[n] if isinstance(n, str) else n
            if bits == 32: s.w[i], s.w[i + 1] = v >> 16 & 0xFFFF, v & 0xFFFF; continue
            d = (v - (s.org + 2 * i + 4)) // 2; assert -(1 << bits - 1) <= d < 1 << bits - 1, n
            s.w[i] = base | d & (1 << bits) - 1
        return s.w
def movl_st(m, n): return 0x2002 | n << 8 | m << 4
def movw_st(m, n): return 0x2001 | n << 8 | m << 4
def movb_st(m, n): return 0x2000 | n << 8 | m << 4
def movl_ld(m, n): return 0x6002 | n << 8 | m << 4
def movb_ld(m, n): return 0x6000 | n << 8 | m << 4
def mov(m, n): return 0x6003 | n << 8 | m << 4
def imm(v, n): return 0xE000 | n << 8 | v & 255
def add(v, n): return 0x7000 | n << 8 | v & 255
def addr(m, n): return 0x300C | n << 8 | m << 4
def cmpeq(m, n): return 0x3000 | n << 8 | m << 4
def xor(m, n): return 0x200A | n << 8 | m << 4
def dt(n): return 0x4010 | n << 8
NOP, RTS = 0x0009, 0x000B
# name, base, step, longs
AREAS = [('RAM-H uncached', 0x26010000, 4, 256), ('RAM-H through the cache', 0x06020000, 4, 2048), ('RAM-H, a line apart', 0x06030000, 1044, 100),
         ('RAM-L', 0x20210000, 4, 256), ('VDP1 VRAM', 0x25C00000, 4, 256), ('VDP2 VRAM A', 0x25E00000, 4, 256), ('VDP2 VRAM B', 0x25E40000, 4, 256),
         ('sound RAM', 0x25A00000, 4, 256), ('sound RAM, rows apart', 0x25A00100, 2052, 60), ('VDP2 VRAM, rows apart', 0x25E00200, 1028, 120)]
RUN = 0x06004000
# an SCU DMA each way between VDP1's memory and work RAM-H: source, destination, its address step, bytes
DMAS = [(0x25C00000, 0x26050100, 0x102, 0x1000), (0x26050100, 0x25C40000, 0x101, 0x1000)]
# then from work RAM-H into both halves of VDP2's VRAM, whose FIFO that fills: without a picture, and under NBG0 in 704 x 448
VRAM2 = [(0x26050100, 0x25E10000, 0x101, 0x1000), (0x26050104, 0x25E50000, 0x101, 0xFF8)]
PICTURE = [(0x10, 0x044E), (0x12, 0xEEEE), (0x14, 0xEEEE), (0x16, 0xEEEE), (0x18, 0xEEEE), (0x1A, 0xEEEE), (0x1C, 0xEEEE), (0x1E, 0xEEEE),
           (0x0E, 0x0300), (0x28, 0x0010), (0x30, 0x8000), (0x20, 0x0001), (0x00, 0x80C3)]
def build():
    a = Asm(0)
    a.op(0); a.op(0x0200); a.op(0x0600); a.op(0x3FF0); a.op(0); a.op(0x0200); a.op(0x0600); a.op(0x3FF0)     # reset vectors
    while a.pc() < 0x200: a.op(0x0600); a.op(0x4000 + 0)                                                    # filled in below: every exception
    # bus controller, as the machine needs it for its work RAM
    for ad, v in ((0xFFFFFFE0, 0xA55A03F1), (0xFFFFFFE4, 0xA55A00FC), (0xFFFFFFE8, 0xA55A5555), (0xFFFFFFEC, 0xA55A0078), (0xFFFFFFF0, 0xA55A0008), (0xFFFFFFF8, 0xA55A0036)):
        a.lit(1, ad); a.lit(0, v); a.op(movl_st(0, 1))
    a.lit(1, 0xFFFF8446); a.op(imm(0, 0)); a.op(movw_st(0, 1))
    a.lit(1, 0x26000000 + 0xF000); a.lit(2, 0x5A7A12C3); a.op(movl_ld(1, 0)); a.op(cmpeq(2, 0)); a.br(0x8900, 'begin', 8)
    a.lit(3, 20000); a.L('delay'); a.op(dt(3)); a.br(0x8B00, 'delay', 8); a.op(movl_st(2, 1))
    a.L('hold'); a.br(0xA000, 'hold', 12); a.op(NOP)
    a.L('begin')
    a.lit(1, 0xFFFFFE92); a.op(imm(0x11, 0)); a.op(movb_st(0, 1))                                          # cache on, purged
    a.lit(1, 0x25B00400); a.lit(0, 0x0200); a.op(movw_st(0, 1))                                             # sound RAM: 4 Mbit
    a.lit(1, 0x20000400); a.lit(2, RUN | 0x20000000); a.lit(3, 512)
    a.L('copy'); a.op(movl_ld(1, 0)); a.op(movl_st(0, 2)); a.op(add(4, 1)); a.op(add(4, 2)); a.op(dt(3)); a.br(0x8B00, 'copy', 8)
    a.lit(1, RUN); a.op(0x402B | 1 << 8); a.op(NOP)                                                       # jmp @r1
    a.pool()
    head = a.done(); assert len(head) * 2 <= 0x400, len(head) * 2
    head += [0] * (0x200 - len(head))
    b = Asm(RUN)
    # r8 results' address, r9 test number, r10 the round (0, 0x40)
    b.br(0xA000, 'start', 12); b.op(NOP)
    b.L('nmi'); b.lit(8, 0x202FF100); b.op(imm(0x40, 9)); b.op(imm(0x40, 10)); b.lit(15, 0x06003FF0); b.br(0xA000, 'go', 12); b.op(NOP)
    b.L('start'); b.lit(8, 0x202FF000); b.op(imm(0, 9)); b.op(imm(0, 10))
    b.L('go')
    for i, (_, base, step, n) in enumerate(AREAS):
        b.lit(4, base); b.lit(5, step); b.lit(6, n); b.lit(3, 'test'); b.op(0x400B | 3 << 8); b.op(NOP)
        if i == 4: b.br(0xA000, 'over', 12); b.op(NOP); b.pool(); b.L('over')
    for i, (src, dst, step, n) in enumerate(DMAS + VRAM2 + VRAM2):
        if i == len(DMAS): b.br(0xA000, 'over3', 12); b.op(NOP); b.pool(); b.L('over3')
        if i in (len(DMAS), len(DMAS + VRAM2)):
            b.lit(1, 0x25F80000)
            for off, v in (PICTURE if i > len(DMAS) else [(0, 0)]): b.op(imm(off, 0)); b.op(addr(1, 0)); b.lit(2, v); b.op(movw_st(2, 0))
        b.lit(4, src); b.lit(5, dst); b.lit(6, n); b.lit(2, step); b.lit(3, 'dma'); b.op(0x400B | 3 << 8); b.op(NOP)
    b.br(0xA000, 'over2', 12); b.op(NOP); b.pool(); b.L('over2')
    b.op(mov(10, 0)); b.op(0x8800); b.br(0x8B00, 'end', 8)                                                 # cmp/eq #0,r0; bf end
    b.lit(1, 0x20100063); b.op(imm(1, 0)); b.op(movb_st(0, 1))
    b.lit(1, 0x2010001F); b.op(imm(0x0E, 0)); b.op(movb_st(0, 1))                                           # CKCHG352; an NMI follows
    b.L('wait'); b.br(0xA000, 'wait', 12); b.op(NOP)
    b.L('end'); b.lit(0, 0x0000D00E); b.op(movw_st(0, 8)); b.L('stop'); b.br(0xA000, 'stop', 12); b.op(NOP)
    b.pool()
    b.L('test')
    b.op(mov(4, 1)); b.op(mov(6, 2)); b.lit(7, 0x5A3C9617)
    b.op(addr(10, 7))
    b.L('w'); b.op(mov(1, 0)); b.op(xor(7, 0)); b.op(movl_st(0, 1)); b.op(addr(5, 1)); b.op(dt(2)); b.br(0x8B00, 'w', 8)
    b.lit(1, 0xFFFFFE92); b.op(imm(0x11, 0)); b.op(movb_st(0, 1))                                          # the reads come from memory
    b.op(mov(4, 1)); b.op(mov(6, 2)); b.op(imm(0xC0 - 256, 11))
    b.L('r'); b.op(movl_ld(1, 3)); b.op(mov(1, 0)); b.op(xor(7, 0)); b.op(cmpeq(0, 3)); b.br(0x8900, 'ok', 8); b.op(imm(0xBA - 256, 11))
    b.L('ok'); b.op(addr(5, 1)); b.op(dt(2)); b.br(0x8B00, 'r', 8)
    b.op(0x4018 | 11 << 8); b.op(addr(9, 11)); b.op(movw_st(11, 8)); b.op(add(4, 8)); b.op(RTS); b.op(add(1, 9))   # shll8
    b.pool()
    b.L('dma')                                                          # r4 to r5, r6 bytes; then compared
    def st(off, r): b.op(imm(off, 0)); b.op(addr(1, 0)); b.op(movl_st(r, 0))
    b.lit(1, 0x25FE0000); b.lit(7, 0x1FFFFFFF); b.lit(3, 7)
    b.op(mov(4, 0)); b.op(0x2009 | 7 << 4); b.op(movl_st(0, 1)); b.op(mov(5, 0)); b.op(0x2009 | 7 << 4); b.op(mov(0, 7)); st(4, 7)
    st(8, 6); st(12, 2); st(20, 3); b.lit(3, 0x101); st(16, 3)
    b.lit(3, 12000); b.L('dw'); b.op(dt(3)); b.br(0x8B00, 'dw', 8)
    b.op(imm(0xC0 - 256, 11)); b.op(mov(6, 2)); b.op(0x4009 | 2 << 8)                                         # shlr2
    b.L('dc'); b.op(movl_ld(4, 0)); b.op(movl_ld(5, 3)); b.op(cmpeq(0, 3)); b.br(0x8900, 'dk', 8); b.op(imm(0xBA - 256, 11))
    b.L('dk'); b.op(add(4, 4)); b.op(add(4, 5)); b.op(dt(2)); b.br(0x8B00, 'dc', 8)
    b.op(0x4018 | 11 << 8); b.op(addr(9, 11)); b.op(movw_st(11, 8)); b.op(add(4, 8)); b.op(RTS); b.op(add(1, 9))
    b.pool()
    body = b.done(); assert len(body) <= 1024, len(body)
    for v in range(4, 0x80): head[2 * v], head[2 * v + 1] = b.lab['nmi'] >> 16, b.lab['nmi'] & 0xFFFF
    return head + body
if __name__ == '__main__':
    open(sys.argv[1], 'w').write('\n'.join('%04x' % (w & 0xFFFF) for w in build()) + '\n')
