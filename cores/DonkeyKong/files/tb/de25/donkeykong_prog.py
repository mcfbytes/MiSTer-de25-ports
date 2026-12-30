#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Made-up ROMs for donkeykong_emu_tb.sv: no game's data. rom.bin (15000 hex bytes: a Z80 program at 0, random graphics,
colour PROMs, sound program and samples), cfg.bin (index 3, the MRA's), dump.bin (index 4).  usage: donkeykong_prog.py DIR"""
import random
import sys
import xml.etree.ElementTree as ET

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


def program(entries):
    a = Asm(0x4000)
    a.w(0xC3, 'start')
    a.org(0x66)                                           # the blank NMI
    a.w(0xC3, 'nmi')
    a.org(0x100)
    a.label('start')
    a.b(0xF3)
    a.w(0x31, 0x6BF0)
    a.put(0x7D84, 0)                                      # NMI off
    a.fill(0x6000, 0x900, 7)                              # work RAM
    a.fill(0x6900, 0x200, 0x35)                           # the sprite list the DMA copies
    for i in range(96):                                   # sprites: y, number, colour, x
        for k, v in enumerate((rnd.randrange(40, 230), rnd.randrange(128), rnd.randrange(16), rnd.randrange(16, 240))):
            a.put(0x6900 + i * 4 + k, v)
    a.fill(0x7400, 0x400, 3)                              # tiles
    for addr, length, first, last in entries:             # what the score system waits for
        a.put(addr, first)
        if length > 1:
            a.put(addr + length - 1, last)
    for i, v in enumerate((0, 0, 1, 1, 1, 0, 0, 1)):      # 7D80-7D87: flip, NMI, DMA, palette bank
        a.put(0x7D80 + i, v)
    a.label('loop')
    a.w(0x21, 0x6BF8)
    a.b(0x34, 0x7E)
    a.w(0x32, 0x7500)
    a.w(0x3A, 0x7500)
    a.w(0x32, 0x6BF9)
    a.w(0xC3, 'loop')
    a.label('nmi')
    a.b(0xF5, 0xE5)
    a.put(0x7D84, 0)
    a.put(0x7D84, 1)
    a.w(0x21, 0x6BFA)
    a.b(0x34)
    for port, at in ((0x7C00, 0x7482), (0x7C80, 0x7483), (0x7D00, 0x7484), (0x7D80, 0x7485)):     # inputs on the screen
        a.w(0x3A, port)
        a.w(0x32, at)
    a.put(0x7D85, 0)                                      # sprite DMA
    a.put(0x7D85, 1)
    a.w(0x3A, 0x6BFA)
    a.w(0x32, 0x7C00)                                     # sound code
    a.w(0x32, 0x6903)                                     # a sprite moves
    for i in range(8):                                    # the effects' triggers follow the frame count's bits
        a.w(0x3A, 0x6BFA)
        a.b(*([0x0F] * (i % 3)))
        a.w(0x32, 0x7D00 + i)
    a.w(0x3A, 0x6BFA)
    a.w(0x32, 0x7C80)
    a.w(0x32, 0x7C81)
    a.w(0x3A, 0x6102)                                     # one score byte changes
    a.b(0x3C)
    a.w(0x32, 0x6102)
    a.b(0xE1, 0xF1, 0xED, 0x45)
    assert a.pc < 0x4000
    return a.done()


def main(d):
    mra = ET.parse('releases/Donkey Kong (US, Set 1).mra').getroot()
    cfg = bytes.fromhex(''.join(''.join(p.text.split()) for r in mra.findall('rom') if r.get('index') == '3' for p in r.findall('part')))
    entries, k = [], 16
    while k + 8 <= len(cfg):
        entries.append((int.from_bytes(cfg[k:k + 4], 'big') & 0xFFFF, int.from_bytes(cfg[k + 4:k + 6], 'big'), cfg[k + 6], cfg[k + 7]))
        k += 8
    img = bytearray(rnd.randrange(256) for _ in range(0x15000))
    img[0:0x4000] = program(entries)
    open(d + '/rom.bin', 'wb').write(bytes(img))
    open(d + '/cfg.bin', 'wb').write(cfg)
    dump = bytearray()
    for addr, length, first, last in entries:
        part = bytearray((len(dump) + i) * 7 + 1 & 255 for i in range(length))
        part[0] = first
        if length > 1:
            part[-1] = last
        dump += part
    assert len(dump) == int(mra.find('nvram').get('size')), (len(dump), mra.find('nvram').get('size'))
    open(d + '/dump.bin', 'wb').write(bytes(dump))


main(sys.argv[1])
