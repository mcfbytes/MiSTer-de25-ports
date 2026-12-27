#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Programs of our own for adam_lock.sh, in place of the machine's three ROMs, and a cartridge of random bytes. Each ROM is a
# straight line of random blocks that ends in a jump to its start; addresses come from two seeds in RAM and from R, so
# that no pass is like the one before. No byte of a vendor ROM is used.
# usage: adam_lock_rom.py SEED DIR     writes DIR/rtl/{bios,eos,writer}.hex, DIR/cart0..2
import os, random, sys
S, D = int(sys.argv[1]), sys.argv[2]
R = random.Random(S); r8 = lambda: R.randrange(256); pick = R.choice
os.makedirs(D + '/rtl', exist_ok=True)
def w(n): return [n & 255, n >> 8]
def out(p, v): return [0x3E, v & 255, 0xD3, p]                    # LD A,v ; OUT (p),A
def put(a, v): return [0x3E, v & 255, 0x32] + w(a)               # LD A,v ; LD (a),A
def get(a): return [0x3A] + w(a)
DCB = lambda i: 0xFEC4 + 21 * i

class Prog:
    def __init__(s, size, adam):
        s.m, s.size, s.adam, s.p = [0] * size, size, adam, 0x100
        s.v = 0xFD00 if adam else 0x73C0                          # NMI count, two seeds, INT count, a scratch byte
        v = s.v
        s.at(0, [0xF3, 0x31] + w(0xFE80 if adam else 0x73B8) + [0xC3, 0, 1])
        # 38: EI ; and 66: count, keep AF. The interrupt handler reads the port that ends the spinner's strobe
        s.at(0x38, [0xC3, 0x80, 0]); s.at(0x66, [0xF5] + get(v) + [0x3C, 0x32] + w(v) + [0xDB, 0xBF, 0xF1, 0xED, 0x45])
        s.at(0x80, [0xF5, 0xDB, 0xFF, 0x32] + w(v + 3) + [0xDB, 0xFC, 0xF1, 0xFB, 0xED, 0x4D])
    def at(s, a, b): s.m[a:a + len(b)] = b
    def add(s, b):
        assert s.p + len(b) < s.size, 'program full'; s.at(s.p, b); s.p += len(b)
    # HL = a random address: bits `clr` of H removed, bits `st` set
    def hl(s, clr, st):
        v = s.v
        return [0xED, 0x5F, 0x4F] + get(v + 1) + [0x81, 0xC6, r8() | 1, 0x32] + w(v + 1) + [0x6F] + get(v + 2) + \
            [0xAD, 0x07, 0xC6, r8(), 0x32] + w(v + 2) + [0xE6, 255 & ~clr, 0xF6, st, 0x67]
    def ram(s): return s.hl(0xA0, 0x80 | pick((0, 0x40, 0x10)) & ~0x20) if s.adam else s.hl(0x9E, pick((0x60, 0x60, 0x40, 0x20)))
    def quiet(s): return [0xF3] + out(0xBF, 0xC0) + out(0xBF, 0x81) + [0xDB, 0xBF]
    def loud(s): return out(0xBF, 0xE0 | R.randrange(4)) + out(0xBF, 0x81) + [0xFB]
    def b_ram(s):
        k = R.randrange(4)
        if k == 0: return s.ram() + [0x36, r8(), 0x7E, 0x2F, 0x77, 0x46]
        if k == 1: return s.ram() + [0x7D, 0x77, 0x2C, 0xBE, 0x34, 0x35, 0xCB, 0x06, 0x5E]
        if k == 2: return s.ram() + [0xEB, 0xD5, 0xE1, 0x7E, 0xAB, 0x77]
        d = 0x8800 if s.adam else 0x6000                          # LDIR of a few bytes
        return s.ram() + [0x11] + w(d + R.randrange(0x100)) + [0x01, R.randrange(1, 40), 0, 0xED, 0xB0]
    def b_vdp(s):
        k = R.randrange(9)
        if k == 0: return out(0xBF, r8()) + out(0xBF, 0x80 | R.randrange(2, 8))
        if k == 1: return [0xF3] + out(0xBF, pick((0, 2))) + out(0xBF, 0x80) + out(0xBF, 0xE0 | pick((0, 8, 16)) | R.randrange(4)) + out(0xBF, 0x81) + [0xFB]
        if k < 5:                                                 # a run of bytes to the picture memory
            return [0xF3] + out(0xBF, r8()) + out(0xBF, 0x40 | R.randrange(64)) + [0xFB, 0x06, r8() | 32] + get(s.v + 1) + [0xD3, 0xBE, 0xC6, r8() | 1, 0x10, 0xFA]
        if k < 7:
            return [0xF3] + out(0xBF, r8()) + out(0xBF, R.randrange(64)) + [0xFB, 0x06, 16, 0xDB, 0xBE, 0x10, 0xFC, 0x32] + w(s.v + 4)
        if k == 7: return [0xDB, 0xBF, 0x32] + w(s.v + 4)
        # sprites near the top of the picture, where registers 5 and 6 are usual
        return [0xF3] + out(0xBF, 0x36) + out(0xBF, 0x85) + out(0xBF, 0) + out(0xBF, 0x40 | 0x1B) + [0xFB, 0x06, 128] + get(s.v + 2) + [0xD3, 0xBE, 0xC6, r8() | 1, 0x10, 0xFA]
    def b_psg(s):
        c = R.randrange(4)
        if c == 3: return out(0xFF, 0xE0 | R.randrange(8)) + out(0xFF, 0xF0 | R.randrange(16))
        return out(0xFF, 0x80 | c << 5 | R.randrange(16)) + out(0xFF, R.randrange(64)) + out(0xFF, 0x90 | c << 5 | R.randrange(16))
    def b_ay(s):
        n = R.randrange(16); v = pick((r8(), 0x38, 0x0F)) if n != 7 else R.randrange(64)
        return out(0x50, n) + out(0x51, v) + [0xDB, 0x52, 0x32] + w(s.v + 4)
    def b_ctrl(s):
        return out(pick((0x80, 0xC0)), 0) + [0xDB, pick((0xFC, 0xFF, 0xFE, 0xFD)), 0x32] + w(s.v + 4) + [0xDB, 0xFF]
    def b_cart(s):                                                # the pages of a big cartridge, by a read of FFC0-FFFF
        b = [0x3A] + w(0xFFC0 + R.randrange(64)) if R.randrange(2) else []
        if R.randrange(3) == 0:                                   # an OCM cartridge: a bank, a byte or a sector of its flash
            b += put(0xFFFC + R.randrange(4), R.randrange(16))
            if R.randrange(2): b += put(0xFFFC, 2) + put(0xFFFF, 1) + put(0xB555, 0xAA) + put(0x8AAA, 0x55) + put(0xB555, 0xA0) + put(R.randrange(0xC000, 0xFF00), r8())
            elif R.randrange(3) == 0: b += put(0xFFFC, 2) + put(0xFFFF, 1) + put(0xB555, 0xAA) + put(0x8AAA, 0x55) + put(0xB555, 0x80) + put(0xB555, 0xAA) + put(0x8AAA, 0x55) + put(R.randrange(0xC000, 0xFF00), 0x30) + get(0xC000) + get(0xC001)
        for _ in range(3): b += s.hl(0, 0x80) + [0x7E, 0x23, 0x46, 0x23, 0x4E]
        return b
    def ops(s, lo, hi):                                           # writes and reads at fixed addresses of a window
        b, a = [], []
        for _ in range(R.randrange(2, 9)):
            x = R.randrange(lo, hi); a.append(x); b += put(x, r8())
            if R.randrange(2): b += get(pick(a) ^ pick((0, 1)))
            if R.randrange(3) == 0: b += [0x21] + w(x) + [0x34, 0x7E]
        for x in a: b += get(x)
        return b
    def b_upper(s):                                               # another memory in the upper window: no stack, no interrupt
        m = pick((2, 2, 2, 1, 3)); low = 0 if s.adam else 3
        if not s.adam: m = pick((0, 2, 2))
        return s.quiet() + out(0x42, pick((0, 0, 1, 3, 5, 9, 31, 40))) + out(0x60 + R.randrange(32), m << 2 | low) + \
            s.ops(0x8000, 0xFE00 if m == 0 else 0xFFC0) + out(0x7F, low if s.adam else 0xF) + out(0x42, 0) + s.loud()
    def b_sgm(s): return out(0x53, R.randrange(2))
    def b_lower(s):                                               # another memory in the lower window: the code runs at E000
        r = out(0x42, pick((0, 1, 2, 7, 15, 31)))
        for _ in range(R.randrange(1, 4)):
            m = pick((2, 2, 1, 3))
            r += out(0x7F, m) + s.ops(0x2000 if m == 3 else 0, 0x8000)
        if R.randrange(2): r += out(0x7F, 0) + out(0x3F, 2) + get(R.randrange(0x2000)) + get(R.randrange(0x4000)) + out(0x3F, 0)
        r += out(0x7F, 0) + out(0x42, 0) + [0xC9]
        a = s.p + 3
        return [0xC3] + w(a + len(r)) + r + s.quiet() + [0x21] + w(a) + [0x11, 0, 0xE0, 0x01] + w(len(r)) + [0xED, 0xB0, 0xCD, 0, 0xE0] + s.loud()
    def dcb(s, i, cmd, buf=0, n=0, sec=0, times=1, at=0):         # `at`: the bytes of this block before these
        b, d = [], DCB(i)
        for k, x in enumerate(w(buf) + w(n) + w(sec) + [0, 0]): b += put(d + 1 + k, x)
        for _ in range(times):                                    # the command, then wait for bit 7, but not for ever
            b += put(d, cmd) + [0x01, 0, 0x10] + get(d) + [0xB7, 0xFA, 0, 0, 0x0B, 0x78, 0xB1, 0x20, 0xF4]
            k = len(b) - 7; b[k:k + 2] = w(s.p + at + len(b))   # JP M to the end
        return b
    def b_net(s):
        k = R.randrange(12)
        if k == 0: return s.dcb(pick((0, 1, 2, 3, 4, 7, 8, 9, 10)), pick((1, 2)))
        if k < 3: return s.dcb(1, 4, 0xDC00 + r8(), R.randrange(1, 4))
        if k == 3: return s.dcb(2, 3, 0x9000 + r8(), R.randrange(1, 24))
        if k == 4: return put(0xFEC0, pick((1, 2)))
        i = pick((4, 4, 5, 6, 7, 8, 9)); n = pick((0x400, 0x400, 0x200, 0x600, 0x901, 1))
        buf = pick((0x8200, 0x9000, 0xA000, 0xC400, 0x2000, 0x5000)) + R.randrange(0x400); sec = R.randrange(24)
        if k < 9: b = s.dcb(i, 4, buf, n, sec, 2)
        else: b = s.dcb(i, 3, buf, n, sec)
        if buf >= 0x8000: b += [0x21] + w(buf + pick((0, 0x1F0, 0x300))) + [0x06, 40, 0xAF, 0xAE, 0x23, 0x10, 0xFC]
        if k == 11:                                               # the same block again, then read
            b += s.dcb(i, 3, buf ^ 0x100, n, sec, 1, len(b)); b += s.dcb(i, 4, buf, 0x400, sec, 2, len(b))
        return b
    def fill(s):
        s.add(out(0x7F, 0 if s.adam else 0xF) + out(0x42, 0))
        for r, x in enumerate((2, 0xE2, 6, 0xFF, 3, 0x36, 7, 0xF4)): s.add(out(0xBF, x) + out(0xBF, 0x80 | r))
        s.add([0xED, 0x56, 0xFB])
        kinds = ['ram'] * 4 + ['vdp'] * 4 + ['psg'] * 2 + ['ay'] * 2 + ['ctrl'] * 2 + ['upper'] * 2
        kinds += ['lower'] * 2 + ['net'] * 6 if s.adam else ['cart'] * 4 + ['sgm']
        n = {}
        while s.p < s.size - 0x400:
            k = pick(kinds); n[k] = n.get(k, 0) + 1; s.add(getattr(s, 'b_' + k)())
        s.add([0xC3] + w(0x100))
        return n
    def save(s, f):
        open(f, 'w').write('\n'.join(' '.join('%02X' % x for x in s.m[i:i + 16]) for i in range(0, s.size, 16)) + '\n')
b = Prog(0x2000, False); nb = b.fill(); b.save(D + '/rtl/bios.hex')
t = Prog(0x8000, True); nt = t.fill(); t.save(D + '/rtl/writer.hex')
# EOS holds its first 8 KB only (de25/NOTES.md). A reset can find its enable still set: leave for the other ROM
e = Prog(0x4000, True); stub = [0x3E, 0, 0xD3, 0x3F, 0xC3, 0, 0]
e.m[:] = [r8() for _ in e.m]; e.at(0, [0xF3, 0x21, 0x20, 0, 0x11, 0, 0xE0, 0x01, 7, 0, 0xED, 0xB0, 0xC3, 0, 0xE0]); e.at(0x20, stub); e.at(0x66, [0xED, 0x45])
e.save(D + '/rtl/eos.hex')
for i, k in enumerate((R.choice((16, 32)), 128, 128)):            # a small one, a MegaCart and an OCM image (cv_cart_detect.sv)
    c = bytearray(R.randbytes(k * 1024))
    if i == 1: c[-0x4000:-0x3FFE] = b'\xAA\x55'
    if i == 2: c[0:2] = b'\xAA\x55'; c[-0x4000:-0x3FFE] = b'\x00\x00'
    open(D + '/cart%d' % i, 'wb').write(c)
print('programs, seed %d: OS-7 %s; SmartWRITER %s' % (S, nb, nt))
