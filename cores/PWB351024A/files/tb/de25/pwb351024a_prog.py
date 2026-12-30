#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up image for pwb351024a_emu.sh: noise for the graphics and samples and two small programs of our own (6809, Z80), which run as
Devastators and as The Main Event. No game data. usage: pwb351024a_prog.py OUTFILE SEED"""
import random
import sys

rnd = random.Random(int(sys.argv[2]))
img = bytearray(rnd.getrandbits(8) for _ in range(0x320000))
for t in range(0x20000, 0x220000, 32):         # some empty tiles and sprites, as in a game
    if rnd.random() < 0.3:
        img[t:t + 32] = bytes(32)
for a in range(0x220000, 0x2A0000):            # samples of the 007232: bit 7 ends one
    img[a] = img[a] & 0x7F if a % 5000 else 0x80
for q in range(4):                             # samples of the 7759, one table for each of its four banks
    u = 0x2A0000 + 0x20000 * q
    img[u:u + 5] = bytes((15, 0x5A, 0xA5, 0x69, 0x55))
    for i in range(16):
        s = 0x100 + i * 0x800
        img[u + 5 + 2 * i:u + 7 + 2 * i] = (s >> 1).to_bytes(2, 'big')
        img[u + s:u + s + 2] = b'\x00\x00'
        p = u + s + 1
        for _ in range(8):
            img[p] = 0x4A + (i & 3)
            p += 129
        img[p:p + 2] = b'\x00\x00'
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


# ---- 6809. Variables from 0x4300 up
sprites = bytearray()
for i in range(128):
    hx, vy = rnd.randrange(0x60, 0x190), rnd.randrange(0x10, 0xF0)
    sprites += bytes([0x80 | (i * 37 & 127) if i % 8 else 0, rnd.getrandbits(8), rnd.getrandbits(8), rnd.getrandbits(8),
                      (rnd.choice((0, 0, 9, 30)) << 2) | (rnd.getrandbits(1) << 1), vy, (rnd.choice((0, 0, 7, 25)) << 2) | (rnd.getrandbits(1) << 1) | hx >> 8, hx & 255])
img[0xCC00:0xD000] = sprites


def st(v, a): o('86%02x b7%04x' % (v, a))


def rng(a_and, a_or): o('fc4300 84%02x 8a%02x 1f01' % (a_and, a_or))                     # X = random address


def copy(first, end):                         # from U on, 8 bytes a turn
    o('8e%04x' % first)
    k = pc
    o('ecc1 ed81' * 4 + '8c%04x' % end), br('26', k)


at(0, 0x8000)
o('1a50 10ce5df0 cc0000 8e4000')
k = pc
o('ed81' * 4 + '8c5400'), br('26', k)                                                       # the work RAM that is used
for v, a in ((1, 0x41C4), (1, 0x41F1), (0xAE, 0x415D), (0x77, 0x41A1), (0, 0x1F80)):     # the scores' first and last bytes
    st(v, a)
o('ce9000'), copy(0x5E00, 0x6000), copy(0, 0x1800), copy(0x2000, 0x3800)                 # palette, tiles
for r, v in ((0x1C00, 0x10), (0x1C80, 0x1B), (0x1D00, 4), (0x1D80, 0x10), (0x1E00, 0x32), (0x1E80, 0), (0x1F00, 0x32),
             (0x3800, 0), (0x3801, 0), (0x3802, 0), (0x3803, 0), (0x3804, 0), (0x1FB0, 0), (0x1FB1, 0), (0x1FB2, 1)):
    st(v, r)
o('cecc00'), copy(0x3C00, 0x4000)
o('cc1234 fd4300 1cef')
loop = pc
o('b71f8c fc4300 44 56 2402 88b4 fd4300 c403 f71f80')                                    # watchdog, a 16-bit LFSR, the ROM bank
rng(0x1F, 0x60), o('a684 b74302')                                                        # a byte of the bank
rng(3, 0x50), o('a684 b84302 a784')                                                      # work RAM
rng(0x17, 0), o('b64302 a784 a684 b74303')                                               # tiles, written and read back
rng(0x17, 0x20), o('b64303 b84300 a784 a684 b74304')
rng(3, 0x3C), o('b64302 1f10 c501 2704 a684 a784')                                       # a sprite's byte
rng(1, 0x5E), o('a684 b84302 a784 a684 b74305')                                          # the palette
o('fc4300 fd1fa0 c30731 fd1fa2 b34302 fd1fa4 fd1fa6')                                    # the 051733: division, square root, its noise
for a, b in ((0x1FA0, 0x5400), (0x1FA2, 0x5402), (0x1FA4, 0x5404), (0x1FA6, 0x5406)):
    o('fc%04x f3%04x fd%04x' % (a, b, b))
o('f64301 c40f'), o('2600')
fix = pc - 1
o('b64300 b71f84 b71f88')                                                                # now and then: a sound command
st(0x40, 0x1F80), rng(0x17, 0), o('a684 b74306 e601 f74307'), st(0, 0x1F80)              # the tile ROM through the 052109
img[fix] = pc - fix - 1
o('7e%04x' % loop)
at(0, 0xF000)                                                                            # vertical blank
o('fc4310 c30001 fd4310 8600 b71d00 8604 b71d00 b64311 b7000c b73a0c f64311 f71810 f7140c f7340c')
o('c43f c105 2606 b64311 b73c0b'), o('3b')
at(0, 0xF080), o('fc4312 c30001 fd4312 3b')                                              # the 051733's timer
at(0, 0xF100), o('3b')
at(0, 0xFFF0), o('f100 f100 f100 f100 f000 f100 f080 8000')

# ---- Z80
Z = 0x10000
at(Z, 0), o('c30001')
at(Z, 0x38), o('f5 e5 3a00a0 322080 3202b0 2a1080 23 221080 e1 f1 fb ed4d')
at(Z, 0x66), o('f5 e5 2a1280 23 221280 e1 f1 ed45')
ym = [(0x14, 0x30)]
for ch in range(8):
    ym += [(0x20 + ch, 0xC7), (0x28 + ch, 0x3A + 5 * ch), (0x30 + ch, 0x10 * ch), (0x38 + ch, 0)]
    for op in range(4):
        n = ch + 8 * op
        ym += [(0x40 + n, 1 + op), (0x60 + n, 0x10), (0x80 + n, 0x1F), (0xA0 + n, 0), (0xC0 + n, 0), (0xE0 + n, 0x0F)]
    ym += [(8, 0x78 | ch)]
for i, (r, v) in enumerate(ym):
    img[Z + 0x400 + 2 * i:Z + 0x402 + 2 * i] = bytes((r, v))
at(Z, 0x100)
o('f3 31f083 ed56 210080 110180 01ef03 3600 edb0')
o('3e14 3200f0 3e02 3200e0')
for r, v in enumerate((0x40, 0x0E, 0x10, 0x20, 0, 0, 0x80, 0x0D, 0, 0x50, 1, 0, 0xFF, 3)):  # the PCM chip: pitch, start, volume, loop, play
    o('3e%02x 32%02xb0' % (v, r))
o('3205b0 320bb0')
o('210004 01%02x%02x' % (len(ym) & 255, len(ym) >> 8))
k = pc
o('7e 3200c0 23 1e08 1d 20fd 7e 3201c0 23 1e14 1d 20fd 0b 78 b1'), br('20', k)
o('3e06 3200e0 fb')
loop = pc
o('2a0080 54 5d 29 29 19 111936 19 220080')                                              # HL = 5 HL + c
o('7c e67f 67 7e 47')                                                                    # a byte of the ROM
o('3a0180 57 e603 f681 67 78 ae 77 7e 320480')                                           # RAM, changed and read back
o('3a00d0 e601 2800')                                                                    # the 7759 is idle: a new sample
fix = pc - 1
o('7a e60f 320090 3e07 3200e0 3e06 3200e0')
img[Z + fix] = pc - fix - 1
o('7a e63f 2000')
fix = pc - 1
o('3a0080 3200b0 3203b0 3205b0 7a e60f f610 3200f0 7a 3208b0 320bb0')                    # new samples, pitch and bank
img[Z + fix] = pc - fix - 1
o('3a0080 e61f 2000')
fix = pc - 1
o('f3 3e29 3200c0 1e08 1d 20fd 7a 3201c0 fb')                                            # a new pitch
img[Z + fix] = pc - fix - 1
o('c3%02x%02x' % (loop & 255, loop >> 8))
open(sys.argv[1], 'wb').write(img)
