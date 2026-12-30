#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for spy_emu.sh: noise for the graphics and samples and two small programs of our own (6809, Z80). No game data.
usage: spy_prog.py OUTFILE SEED"""
import random
import sys

rnd = random.Random(int(sys.argv[2]))
img = bytearray(rnd.getrandbits(8) for _ in range(0x230100))
for t in range(0x28000, 0x1A8000, 32):         # some empty tiles and sprites, as in a game
    if rnd.random() < 0.3:
        img[t:t + 32] = bytes(32)
for a in range(0x1B0000, 0x230000):            # samples: bit 7 ends one
    img[a] = img[a] & 0x7F if a % 5000 else 0x80
base = pc = 0


def at(b, a):
    global base, pc
    base, pc = b, a


def o(code):
    global pc
    b = bytes.fromhex(code)
    img[base + pc:base + pc + len(b)] = b
    pc += len(b)


def br(code, to): o(code + '%02x' % ((to - pc - 2) & 255))


# ---- 6809. Variables from 0x1800 up, above the page that the palette and the 052591's RAM cover
sprites = bytearray()
for i in range(128):
    hx, vy = rnd.randrange(0x60, 0x190), rnd.randrange(0x10, 0xF0)
    sprites += bytes([0x80 | (i * 37 & 127) if i % 8 else 0, rnd.getrandbits(8), rnd.getrandbits(8), rnd.getrandbits(8),
                      (rnd.choice((0, 0, 9, 30)) << 2) | (rnd.getrandbits(1) << 1), vy, (rnd.choice((0, 0, 7, 25)) << 2) | (rnd.getrandbits(1) << 1) | hx >> 8, hx & 255])
img[0xCC00:0xD000] = sprites


def ctl(v): o('86%02x b73f90' % v)


def rng(a_and, a_or, reg='1f01'): o('fc1800 84%02x 8a%02x' % (a_and, a_or) + reg)       # X = random address


def copy(first, end):                         # from U on, 8 bytes a turn
    o('8e%04x' % first)
    k = pc
    o('ecc1 ed81' * 4 + '8c%04x' % end), br('26', k)


at(0, 0x8000)
o('1a50 10ce1af0'), ctl(0)
o('cc0000 8e0800')
k = pc
o('ed81' * 4 + '8c1a00'), br('26', k)                                                       # the work RAM that is used
o('8611 b709a0'), ctl(0x10), o('ce9000'), copy(0, 0x800), ctl(0)                         # the score's first byte; the palette
copy(0x2000, 0x3800), copy(0x4000, 0x5800)                                               # tiles
for r, v in ((0x3C00, 0x10), (0x3C80, 0x1B), (0x3D00, 4), (0x3D80, 0x10), (0x3E00, 0x32), (0x3E80, 0), (0x3F00, 0x32),
             (0x5800, 0), (0x5801, 0), (0x5802, 0), (0x5803, 0), (0x5804, 0)):
    o('86%02x b7%04x' % (v, r))
o('cecc00'), copy(0x5C00, 0x6000)
ctl(0x20), o('8600 b70200 ced000')                      # the 052591's program: 64 words of 5 bytes at one address
o('108e0140')
k = pc
o('a6c0 b70000 313f'), br('26', k)
ctl(0xA0), copy(0, 0x200), ctl(0x60)                                                      # its RAM, then it runs
o('cc1234 fd1800 1cef')
loop = pc
o('b73fa0 fc1800 44 56 2402 88b4 fd1800 f73f80')                                          # watchdog, a 16-bit LFSR, the ROM bank
rng(0x1F, 0x60), o('a684 b71802')                                                         # a byte of the bank
rng(7, 0x10), o('a684 b81802 a784')                                                       # work RAM
rng(0x17, 0x20), o('b61802 a784 a684 b71803')                                             # tiles, written and read back
rng(0x17, 0x40), o('b61803 b81800 a784 a684 b71804')
rng(3, 0x5C), o('b61802 1f10 c501 2704 a684 a784')                                        # a sprite's byte read
ctl(0x50), rng(7, 0), o('a684 b81802 a784 a684 b71805'), ctl(0x40)                        # the palette
o('f61801 c40f')
fix = pc
o('2600')
o('b61800 b73fb0 b73fc0')                                                                 # now and then: a sound command
ctl(0x04), rng(0x1F, 0x20), o('a684 b71806 e601 f71807'), ctl(0xA0)                       # the tile ROM through the 052109
rng(7, 0), o('a684 b81806 a784 a684 b71808'), ctl(0x40)                                   # the 052591's RAM, then it runs again
img[fix + 1] = pc - fix - 2
o('7e%04x' % loop)
at(0, 0xF000)                                                                             # vertical blank
o('fc1810 c30001 fd1810 8600 b73d00 8604 b73d00 b61811 b7200c b75a0c f61811 f73810 f7340c f7540c')
o('c43f c105 2606 b61811 b75c0b'), o('3b')
at(0, 0xF100), o('3b')
at(0, 0xFFF0), o('f100 f100 f100 f100 f000 f100 f100 8000')

# ---- Z80
at(0x1A8000, 0), o('c30001')
at(0x1A8000, 0x38), o('f5 e5 3a00d0 322080 320290 320290 2a1080 23 221080 e1 f1 fb ed4d')
at(0x1A8000, 0x66), o('f5 e5 3e04 3200c0 3e80 3201c0 3e01 3201c0 3a3080 3200c0 2a1280 23 221280 e1 f1 ed45')
ym = [(1, 0x20), (0xBD, 0), (8, 0)]
for ch in range(9):
    m = (0, 1, 2, 8, 9, 10, 16, 17, 18)[ch]
    for op in (m, m + 3):
        ym += [(0x20 + op, 0x21 + ch % 3), (0x40 + op, 0x08), (0x60 + op, 0xF4), (0x80 + op, 0x24)]
    ym += [(0xA0 + ch, 0x41 + 23 * ch), (0xC0 + ch, 0x06), (0xB0 + ch, 0x2E if ch < 5 else 0x0A)]
ym += [(2, 0xE0), (4, 1)]
for i, (r, v) in enumerate(ym):
    img[0x1A8400 + 2 * i:0x1A8402 + 2 * i] = bytes((r, v))
at(0x1A8000, 0x100)
o('f3 31f087 ed56 210080 110180 01ef07 3600 edb0')
o('3e e4 32 00 90')
for c in (0xA0, 0xB0):                                                                    # both PCM chips: pitch, start, volume, loop, play
    for r, v in enumerate((0x40, 0x0E, 0x10, 0x20, 0, 0, 0x80, 0x0D, 0, 0x50, 1, 0, 0xFF, 3)):
        o('3e%02x 32%02x%02x' % (v, r, c))
    o('3205%02x 320b%02x' % (c, c))
o('210004 06%02x' % len(ym))
k = pc
o('7e 323080 3200c0 23 0e04 0d 20fd 7e 3201c0 23 0e08 0d 20fd'), br('10', k)
o('fb')
loop = pc
o('2a0080 54 5d 29 29 19 111936 19 220080')                                               # HL = 5 HL + c
o('7c e67f 67 7e 47')                                                                     # a byte of the ROM
o('3a0180 57 e603 f681 67 78 ae 77 7e 320480')                                            # RAM, changed and read back
o('7a e63f 2000')
fix = pc - 1
o('3a0080 3200b0 3203a0 3205a0 7a 320090 3208b0 320bb0')                                  # new samples, pitch and bank
img[0x1A8000 + fix] = pc - fix - 1
o('3a0080 e61f 2000')
fix = pc - 1
o('f3 3ea0 323080 3200c0 7a 3201c0 fb')                                                   # a new pitch
img[0x1A8000 + fix] = pc - fix - 1
o('c3%02x%02x' % (loop & 255, loop >> 8))
open(sys.argv[1], 'wb').write(img)
