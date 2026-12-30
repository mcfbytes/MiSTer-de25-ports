#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Made-up ROMs for galaga_emu_tb.sv: no game's data. A800 bytes in the MRA's order (three Z80 programs, sprite and tile
graphics, two MCU programs), the score configuration (index 3) and the score file (index 4).  usage: galaga_prog.py DIR"""
import random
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

    def w(self, op, n):           # opcode with an absolute address, a number or a label
        self.b(op)
        if isinstance(n, str):
            self.fix.append((self.pc, n))
            n = 0
        self.b(n, n >> 8)

    def done(self):
        for at, n in self.fix:
            self.m[at], self.m[at + 1] = self.lab[n] & 255, self.lab[n] >> 8
        return bytes(self.m)

    def put(self, addr, val):     # ld a,val ; ld (addr),a
        self.b(0x3E, val)
        self.w(0x32, addr)

    def fill(self, addr, n, seed):   # ld hl ; ld bc ; loop: ld a,l ; add a,seed ; xor h ; ld (hl),a ; inc hl ; dec bc ; ld a,b ; or c ; jr nz
        self.w(0x21, addr)
        self.w(0x01, n)
        self.b(0x7D, 0xC6, seed, 0xAC, 0x77, 0x23, 0x0B, 0x78, 0xB1, 0x20, 0xF5)


def cpu1():
    a = Asm(0x4000)
    a.w(0xC3, 'start')
    a.org(0x38)                                   # the vertical blank interrupt
    a.b(0xF5, 0xE5)                               # push af, hl
    a.put(0x6820, 0)
    a.put(0x6820, 1)
    a.w(0x21, 0x8B00); a.b(0x34, 0x7E)            # count frames
    a.w(0x32, 0x8042)
    a.w(0x3A, 0x8A20); a.w(0x32, 0x8043)          # show the scores' first bytes
    a.w(0x3A, 0x83ED); a.w(0x32, 0x8044)
    a.w(0x3A, 0x8A30); a.b(0x3C); a.w(0x32, 0x8A30)   # and change one, so the extraction has something to save
    a.b(0xE1, 0xF1, 0xFB, 0xED, 0x4D)             # pop, ei, reti
    a.org(0x66)                                   # the 06xx timer
    a.b(0xF5)
    a.w(0x3A, 0x7000); a.w(0x32, 0x8B01)
    a.w(0x3A, 0x7100); a.w(0x32, 0x8B02)
    a.b(0xF1, 0xED, 0x45)
    a.org(0x100)
    a.label('start')
    a.b(0xF3)
    a.w(0x31, 0x9AF0)                             # stack in work RAM 3
    a.b(0xED, 0x56)                               # im 1
    a.put(0x6820, 0); a.put(0x6822, 0); a.put(0x6823, 0)
    a.fill(0x8000, 0x800, 3)                      # tile RAM
    a.fill(0x8800, 0x400, 7)
    a.fill(0x9000, 0x400, 11)
    a.fill(0x9800, 0x300, 13)
    for i in range(64):                           # sprites: number, colour, position, size and flips
        a.put(0x8B80 + i, rnd.randrange(256)); a.put(0x9380 + i, rnd.randrange(64, 220)); a.put(0x9B80 + i, rnd.randrange(16))
    a.put(0x8A20, 0x00); a.put(0x8A20 + 0x2C, 0x18); a.put(0x83ED, 0x00); a.put(0x83ED + 5, 0x24)   # the score checks
    for i in range(32):
        a.put(0x6800 + i, (i * 5 + 3) & 15)       # sound registers
    for i, v in enumerate((1, 0, 1, 0, 1, 1)):
        a.put(0xA000 + i, v)                      # stars on
    a.put(0x0000, 1)                              # tile bank
    for i in range(8):
        a.w(0x3A, 0x6800 + i); a.w(0x32, 0x8B10 + i)   # DIP switches
    a.put(0x7100, 0xA8); a.put(0x7000, 0x20)      # a command to the 54xx
    a.put(0x6821, 1); a.put(0x6822, 0); a.put(0x6823, 1); a.put(0x6820, 1)
    a.put(0x7100, 0x71)                           # the 51xx, read, with its timer
    a.b(0xFB)
    a.label('loop')
    a.w(0x21, 0x8B20); a.b(0x34, 0x7E)
    a.w(0x32, 0x8100); a.w(0x32, 0x9820)
    a.b(0x47, 0xE6, 0x0F); a.w(0x32, 0x6815)      # ld b,a ; and 15: a sound register follows
    a.w(0x3A, 0x8A24); a.w(0x32, 0x8101)
    a.w(0x3A, 0x83EF); a.w(0x32, 0x8102)
    a.w(0xC3, 'loop')
    return a.done()


def cpu23(n):
    a = Asm(0x1000)
    a.w(0xC3, 'start')
    a.org(0x38)
    a.b(0xF5); a.put(0x6821, 0); a.put(0x6821, 1); a.b(0xF1, 0xFB, 0xED, 0x4D)
    a.org(0x66)
    a.b(0xF5); a.w(0x3A, 0x9901); a.b(0x3C); a.w(0x32, 0x9901); a.w(0x32, 0x6811); a.b(0xF1, 0xED, 0x45)
    a.org(0x100)
    a.label('start')
    a.w(0x31, 0x9A00 + 0x40 * n)
    a.b(0xED, 0x56, 0xFB)
    a.label('loop')
    a.w(0x21, 0x9100 + n); a.b(0x34, 0x7E)
    a.w(0x32, 0x8200 + n); a.b(0xE6, 0x0F); a.w(0x32, 0x6800 + n * 3)
    a.w(0x3A, 0x8B00); a.w(0x32, 0x8210 + n)
    a.w(0xC3, 'loop')
    return a.done()


def main(d):
    rand = lambda n: bytes(rnd.randrange(256) for _ in range(n))
    # the 51xx: A <- R0 (the stick), port O <- A, for ever; the 54xx: random
    img = cpu1() + cpu23(1) + cpu23(2) + rand(0x2000) + rand(0x2000) + bytes((0x13, 0x01)) * 0x200 + rand(0x400)
    assert len(img) == 0xA800
    open(d + '/rom.bin', 'wb').write(img)
    # START_WAIT, CHECK_WAIT, CHECK_HOLD, WRITE_HOLD, WRITE_REPEATCOUNT, WRITE_REPEATWAIT, PAUSEPAD, CHANGEMASK; then the MRA's two entries
    cfg = bytes.fromhex('00008000' '0100' '0002' '0002' '0001' '00ff' '04' '00' '00008a20002d0018' '000083ed00060024')
    open(d + '/cfg.bin', 'wb').write(cfg)
    dump = bytearray((i * 7 + 1) & 255 for i in range(0x33))
    dump[0], dump[0x2C], dump[0x2D], dump[0x32] = 0x00, 0x18, 0x00, 0x24
    open(d + '/dump.bin', 'wb').write(bytes(dump))


main(sys.argv[1])
