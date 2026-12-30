#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Made-up ROMs for pacman_emu_tb.sv: no game's data. rom.bin (D400 bytes, the MRAs' order: program, graphics, PROMs), jr.bin
(E400, Jr. Pac-Man's: its program XORed with the table of rtl/pacman.vhd), cfg.bin (index 3, the MRA's), dump.bin (index 4).
usage: pacman_prog.py DIR"""
import random
import re
import sys

rnd = random.Random(1)


class Asm:
    def __init__(self, size):
        self.m, self.pc, self.lab, self.fix = bytearray(size), 0, {}, []

    def org(self, a):
        self.pc = a

    def b(self, *v):
        for x in v:
            self.m[self.pc] = x & 255
            self.pc += 1

    def label(self, n):
        self.lab[n] = self.pc

    def w(self, op, n):
        self.b(op)
        if isinstance(n, str):
            self.fix.append((self.pc, n))
            n = 0
        self.b(n, n >> 8)

    def done(self):
        for at, n in self.fix:
            self.m[at], self.m[at + 1] = self.lab[n] & 255, self.lab[n] >> 8
        return bytes(self.m)

    def put(self, addr, val):
        self.b(0x3E, val)
        self.w(0x32, addr)

    def fill(self, addr, n, seed):
        self.w(0x21, addr)
        self.w(0x01, n)
        self.b(0x7D, 0xC6, seed, 0xAC, 0x77, 0x23, 0x0B, 0x78, 0xB1, 0x20, 0xF5)

    def out(self, port, val):
        self.b(0x3E, val, 0xD3, port)


def program():
    a = Asm(0x4000)
    a.w(0xC3, 'start')
    for vec, tail in ((0x38, (0xFB, 0xED, 0x4D)), (0x66, (0xED, 0x45))):      # the blank interrupt; Van-Van and Dream Shopper: NMI
        a.org(vec)
        a.w(0xC3, 'isr%d' % vec)
        a.org(0x3000 if vec == 0x38 else 0x3100)
        a.label('isr%d' % vec)
        a.b(0xF5)
        a.put(0x5000, 0); a.put(0x5000, 1)
        a.put(0x50C0, 1)                                  # watchdog; Ali Baba: sound on
        a.put(0x50C2, 0); a.put(0x50C2, 1)                # Ali Baba: interrupt enable (the others: watchdog)
        a.w(0x21, 0x4C00); a.b(0x34, 0x7E); a.w(0x32, 0x4042)
        a.w(0x3A, 0x5000); a.w(0x32, 0x4043)              # IN0, IN1, DIP switches on the screen
        a.w(0x3A, 0x5040); a.w(0x32, 0x4044)
        a.w(0x3A, 0x5080); a.w(0x32, 0x4045)
        a.w(0x3A, 0x4E88); a.w(0x32, 0x4046)              # the scores, and one changes
        a.w(0x3A, 0x4E89); a.b(0x3C); a.w(0x32, 0x4E89)
        a.b(0xF1, *tail)
        assert a.pc <= (0x3100 if vec == 0x38 else 0x3200)
    a.org(0x100)
    a.label('start')
    a.b(0xF3)
    a.w(0x31, 0x4FC0)
    a.b(0xED, 0x56)                                       # im 1
    a.put(0x5000, 0); a.put(0x5003, 0)
    a.fill(0x4000, 0x800, 3)                              # tiles and colours
    a.fill(0x4C00, 0x200, 7)
    a.fill(0x4FF0, 0x10, 0x35)                            # sprite numbers and colours
    for i in range(16):
        a.put(0x5060 + i, rnd.randrange(32, 220))         # sprite positions
    for i in range(32):
        a.put(0x5040 + i, (i * 5 + 3) & 15)               # sound registers
    a.put(0x5001, 1)
    for port, val in ((1, 0x8F), (1, 0x20), (1, 0x90), (2, 0xAF), (2, 0x11), (2, 0xB0)):     # two SN76489
        a.out(port, val)
    for reg, val in ((0, 0x40), (1, 1), (7, 0x38), (8, 15), (6, 9)):                          # YM2149
        a.out(7, reg); a.out(6, val)
    for addr, val in ((0x4E88, 0), (0x4E8B, 0), (0x43ED, 0x40), (0x43F2, 0x40), (0x43D1, 0x48)):   # the score checks
        a.put(addr, val)
    a.put(0x9005, 0x5A); a.w(0x3A, 0x9005); a.w(0x32, 0x4047)    # Ali Baba's second RAM
    a.put(0x5000, 1); a.put(0x50C2, 1); a.put(0x50C0, 1)
    a.b(0xFB)
    a.label('loop')
    a.w(0x21, 0x4C20); a.b(0x34, 0x7E)
    a.w(0x32, 0x4100); a.w(0x32, 0x4500); a.w(0x32, 0x9007)
    a.b(0x47, 0xE6, 0x0F); a.w(0x32, 0x5055)              # a volume register follows
    a.w(0x3A, 0x9007); a.w(0x32, 0x4101)
    a.w(0x3A, 0x4E8A); a.w(0x32, 0x4102)
    a.put(0x50C0, 1)
    a.w(0xC3, 'loop')
    return a.done()


def table(src, name):
    body = re.search(r'constant %s[^;]*?:=\s*\((.*?)\);' % name, src, re.S).group(1)
    body = re.sub(r'--[^\n]*', '', body)
    return [int(x, 16) for x in re.findall(r'x"([0-9A-Fa-f]+)"', body)]


def main(d):
    rand = lambda n: bytes(rnd.randrange(256) for _ in range(n))
    prg = program()
    gfx, proms = rand(0x5000), rand(0x400)
    img = prg + prg + gfx + proms
    assert len(img) == 0xD400
    open(d + '/rom.bin', 'wb').write(img)
    src = open('rtl/pacman.vhd', encoding='latin-1').read()
    val, cnt = table(src, 'JR_VAL_TBL'), table(src, 'JR_CNT_TBL')
    assert len(val) >= 80 and len(cnt) >= 80, (len(val), len(cnt))
    bounds, acc = [], 0
    for i in range(80):
        bounds.append(acc)
        acc = (acc + cnt[i]) & 0xFFFF
    jr = bytearray(prg + bytes(0x6000))
    for at in range(len(jr)):
        v = val[0]
        for i in range(80):
            if at >= bounds[i]:
                v = val[i]
        jr[at] ^= v
    jr += rand(0x4000) + rand(0x400)
    assert len(jr) == 0xE400
    open(d + '/jr.bin', 'wb').write(bytes(jr))
    cfg = bytes.fromhex('0000000000ff0002000200010 0ff0200'.replace(' ', '') + '00004e8800040000' + '000043ed00064040' + '000043d100014848')
    open(d + '/cfg.bin', 'wb').write(cfg)
    dump = bytearray((i * 7 + 1) & 255 for i in range(11))
    dump[0], dump[3], dump[4], dump[9], dump[10] = 0, 0, 0x40, 0x40, 0x48
    open(d + '/dump.bin', 'wb').write(bytes(dump))


main(sys.argv[1])
