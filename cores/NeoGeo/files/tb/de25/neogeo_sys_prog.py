#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the ROM images tb/de25/neogeo_sys.sh runs: made up here from a seed, no game or BIOS data. A 68000 program
# (system ROM and P ROM) and a Z80 program (M1) of random reads, writes, jumps, bank switches and sound writes.
# usage: neogeo_sys_prog.py OUTDIR SEED   100 and up: the Z80's program is random bytes; 200 and up: a CD system, whose
#        BIOS works on its RAM, upload zone and DMA; 220 to 229: whose Z80 plays ADPCM from
#        the PCM RAM; 300 and up: with the PCM RAM in DDR, no interrupts; 400 and up: a cartridge whose program also works on
#        the port zone's chips (SMA, PVC, extra RAM, PRO-CT0, link MCU, banks); 500 and up: and writes the memory card
#             -> {sp,s1,p,c,m1,v}.hex, 16-bit words in address order
import random
import sys

out, seed = sys.argv[1], int(sys.argv[2])
R = random.Random(seed)
CD = 200 <= seed < 400
SND = 220 <= seed < 230


class Asm68:
    def __init__(s, size):
        s.w = [R.randrange(65536) for _ in range(size // 2)]
        s.pc = 0

    def org(s, a):
        s.pc = a

    def e(s, *ws):
        for x in ws:
            s.w[s.pc // 2] = x & 0xFFFF
            s.pc += 2

    def l(s, v):
        s.e(v >> 16, v)

    def move_w_imm(s, v, a):
        s.e(0x33FC, v); s.l(a)

    def move_b_imm(s, v, a):
        s.e(0x13FC, v); s.l(a)

    def rd(s, a, d, size='w'):
        s.e({'w': 0x3039, 'l': 0x2039, 'b': 0x1039}[size] | d << 9); s.l(a)

    def wr(s, d, a, size='w'):
        s.e({'w': 0x33C0, 'l': 0x23C0, 'b': 0x13C0}[size] | d); s.l(a)


# system ROM, 128 KB, seen at 0xC00000 and, out of reset, at 0
sp = Asm68(0x20000)
sp.org(0)
sp.l(0x0010F300); sp.l(0x00C00402)
for v in range(2, 64):
    sp.l(0x00C00400)
sp.org(0x64); sp.l(0x00C00300); sp.l(0x00C00320); sp.l(0x00C00320)
for a, ack in ((0x300, 7 if CD else 4), (0x320, 7 if CD else 3)):
    sp.org(a)
    sp.e(0x5279); sp.l(0x0010F000 + (a & 0x20))           # addq.w #1,abs
    sp.move_w_imm(ack, 0x3C000C)
    sp.e(0x4E73)
sp.org(0x402)
sp.move_b_imm(0, 0x300001)
sp.move_b_imm(0, 0x3A001B)                                # cartridge S ROM and M1; the vectors stay the system ROM's
sp.move_w_imm(0x1000, 0x3C0006)
sp.move_w_imm(7, 0x3C000C)
# the palette, then sprites and the fix map: random words over the slow and the fast VRAM
sp.e(0x207C); sp.l(0x400000)                              # movea.l #$400000,a0
sp.e(0x303C, 0xFFF); sp.e(0x223C); sp.l(R.randrange(1 << 32))
top = sp.pc
sp.e(0x30C1, 0xE799, 0xD280)                              # move.w d1,(a0)+; rol.l #3,d1; add.l d0,d1
sp.e(0x51C8); sp.e(top - sp.pc)
sp.move_w_imm(1, 0x3C0004)
for base, n in ((0x0000, 0x0BFF), (0x7000, 0x47F), (0x8000, 0x5FF)):
    sp.move_w_imm(base, 0x3C0000)
    sp.e(0x303C, n)                                       # move.w #n,d0
    sp.e(0x223C); sp.l(R.randrange(1 << 32))              # move.l #x,d1
    top = sp.pc
    sp.wr(1, 0x3C0002)
    sp.e(0xE799)                                          # rol.l #3,d1
    sp.e(0xD280)                                          # add.l d0,d1
    sp.move_b_imm(0, 0x300001)
    sp.e(0x51C8); sp.e(top - sp.pc)                       # dbra d0,top
sp.move_w_imm(200, 0x3C0008); sp.move_w_imm(0x3000, 0x3C000A)
sp.move_w_imm(0x10F0, 0x3C0006)
if not 300 <= seed < 400: sp.e(0x46FC, 0x2000)                       # interrupts on
if not CD:
    sp.e(0x4EF9); sp.l(0x000200)
else:
    AREAS = {0: 0x121, 4: 0x127, 5: 0x129}                # sprites, Z80, fix: the "allow" registers
    if seed >= 300: AREAS[1] = 0x123                      # PCM
    if SND: del AREAS[4]                                  # the Z80 keeps its RAM
    ram = lambda: 0x400 + 2 * R.randrange(0x7F000) if R.random() < 0.6 else 0x110000 + 2 * R.randrange(0x77000)
    area = 0
    sp.move_w_imm(0x0330, 0xFF0004)
    for r in AREAS.values(): sp.move_b_imm(1, 0xFF0000 + r)
    if SND: sp.move_b_imm(1, 0xFF0127)
    sp.move_b_imm(4, 0xFF0105)                            # the Z80's program: 2 KB of random bytes, then run
    if SND:                                               # or 8 KB from the table at 0xC18000 (below)
        sp.e(0x207C); sp.l(0xE00000); sp.e(0x227C); sp.l(0xC18000); sp.e(0x303C, 0x1FFF)
        top = sp.pc
        sp.e(0x30D9, 0x51C8); sp.e(top - sp.pc)           # move.w (a1)+,(a0)+
    else:
        sp.e(0x207C); sp.l(0xE00000); sp.e(0x303C, 0x7FF); sp.e(0x223C); sp.l(R.randrange(1 << 32))
        top = sp.pc
        sp.e(0x30C1, 0xE799, 0xD280, 0x51C8); sp.e(top - sp.pc)
    sp.move_b_imm(0, 0xFF0147); sp.move_b_imm(1, 0xFF0183)
    sp.move_b_imm(0, 0xFF0105)
    LOOP = sp.pc
    for i in range(2200):
        k = R.randrange(100)
        d, s = R.randrange(6), R.randrange(6)
        if k < 28: sp.rd(ram(), d, R.choice('wwl'))
        elif k < 50: sp.wr(d, ram() & ~1, R.choice('wwlb'))
        elif k < 54: sp.wr(d, 0x400000 + 2 * R.randrange(0x1000))
        elif k < 58:
            area = R.choice(list(AREAS))
            sp.move_b_imm(area, 0xFF0105); sp.move_b_imm(1, 0xFF0000 + AREAS[area])
        elif k < 60:
            sp.move_b_imm(R.randrange(4), 0xFF01A1); sp.move_b_imm(R.randrange(2), 0xFF01A3)
        elif k < 62: sp.move_b_imm(0, 0xFF0000 + AREAS[R.choice(list(AREAS))] + 0x20)
        elif k < 74 and area != 4: sp.wr(d, 0xE00000 + 2 * R.randrange(0x7F000), R.choice('wwb'))
        elif k < 80 and area != 4: sp.rd(0xE00000 + 2 * R.randrange(0x7F000), d)
        elif k < 88:                                      # DMA: a copy, a fill or a byte copy, of a few words
            mc = R.choice((0xFE6D, 0xFFCD, 0xF2DD, 0xFF89))
            up = 0xE00000 + 2 * R.randrange(0x7F000)
            src = ram(); dst = up if R.random() < 0.6 and area != 4 else ram()
            if mc in (0xFFCD, 0xFF89): src = dst
            for reg, v in ((0x64, src >> 16), (0x66, src), (0x68, dst >> 16), (0x6A, dst), (0x6C, R.randrange(65536)),
                           (0x70, 0), (0x72, R.randrange(1, 40)), (0x7E, mc)): sp.move_w_imm(v, 0xFF0000 + reg)
            sp.move_b_imm(0x40, 0xFF0061)
            sp.e(0x4E71, 0x4E71)
        elif k < 92: sp.e(0xD080 | d << 9 | s)
        elif k < 96: sp.e(0xB180 | d << 9 | s)
        elif k < 98 and seed < 300: sp.rd(R.choice((0xFF011C, 0xFF0004, 0xFF0160, 0x3C0002, 0x3C0006, 0x300000, 0x380000)), d)
        else: sp.move_b_imm(0, 0x300001)
    sp.move_b_imm(0, 0x300001)
    sp.e(0x4EF9); sp.l(0xC00000 + LOOP)
    assert sp.pc < 0x18000

# P ROM, 2 MB: 1 MB at 0, the rest banked at 0x200000
p = Asm68(0x200000)
p.org(0x200)
LOOP = p.pc


def rnd_addr():
    k = R.randrange(100)
    if k < 40: return R.randrange(0x80000) * 2                       # P ROM
    if k < 55: return 0x200000 + 2 * R.randrange(0x7FF00)            # banked P ROM
    if k < 80: return 0x100000 + 2 * R.randrange(0x7000)             # work RAM
    if k < 84: return 0x400000 + 2 * R.randrange(0x1000)             # palette
    if k < 88: return 0xC00000 + 2 * R.randrange(0x10000)            # system ROM
    if k < 92: return 0xD00000 + 2 * R.randrange(0x8000)             # backup RAM
    if k < 94: return 0x800000 + 2 * R.randrange(0x400)              # memory card
    return R.choice((0x3C0002, 0x3C0006, 0x300000, 0x320000, 0x340000, 0x380000, 0x300080, 0x3E0000, 0x3C000A))


p.move_b_imm(0, 0x3A001D)                                            # backup RAM writable
if seed >= 500: p.move_b_imm(0, 0x3A0005); p.move_b_imm(0, 0x3A0017)   # and the memory card
PORT = ([0x2FE446] * 2 + [0x2FFFF0, 0x2FFFF8, 0x2FFFFA, 0x2FFFC0, 0x2FFFCC, 0x2FFFE4, 0x2FFFEC, 0x2FFFD8, 0x2FFFDA] +   # SMA
        list(range(0x2FFFE0, 0x2FFFF4, 2)) + [0x2FFFF4] * 2 + [0x280000])   # PVC, MS5P, the sync port
for i in range(6000):
    if seed >= 400 and R.random() < 0.3:
        a = R.choice(PORT) if R.random() < 0.6 else R.choice((0x200000, 0x2FE000)) + 2 * R.randrange(0x1000)
        d = R.randrange(6)
        if R.random() < 0.5: p.rd(a, d, R.choice('wwb'))
        elif R.random() < 0.5: p.wr(d, a, R.choice('wwb'))
        else: p.move_w_imm(R.randrange(65536), a)
        continue
    if seed >= 500 and R.random() < 0.1:
        p.wr(R.randrange(6), 0x800000 + 2 * R.randrange(0x400))
        continue
    k = R.randrange(100)
    d, s = R.randrange(6), R.randrange(6)
    if k < 46:
        a = rnd_addr()
        size = R.choice('wwwlb')
        if (a >> 16) in (0x30, 0x32, 0x34, 0x38, 0x3C, 0x3E, 0x80): size = 'w' if (a >> 16) != 0x32 else 'b'
        if size == 'b': a += R.randrange(2)
        if a == 0x320001: a = 0x320000
        p.rd(a, d, size)
    elif k < 58:
        p.wr(d, 0x100000 + 2 * R.randrange(0x7000), R.choice('wwlb'))
    elif k < 61:
        p.wr(d, 0x400000 + 2 * R.randrange(0x1000))
    elif k < 63:
        p.wr(d, 0xD00000 + 2 * R.randrange(0x8000), R.choice('wb'))
    elif k < 65:
        p.move_w_imm(R.choice((0, 0x7000, 0x8000, 0x8200)) + R.randrange(0x180), 0x3C0000)
        p.wr(d, 0x3C0002)
    elif k < 66:
        p.move_b_imm(R.randrange(1), 0x2FFFF0)                        # P bank
    elif k < 68:
        p.move_b_imm(R.randrange(1, 256), 0x320000)                   # sound command
    elif k < 70:
        p.move_b_imm(0, 0x300001)
    elif k < 80: p.e(0xD080 | d << 9 | s)                             # add.l
    elif k < 88: p.e(0xB180 | d << 9 | s)                             # eor.l
    elif k < 94: p.e(0xE198 | R.randrange(8) << 9 | d)                # rol.l
    elif k < 97: p.e(0xC0C0 | d << 9 | s)                             # mulu
    else: p.e(0x4E71)
p.move_b_imm(0, 0x300001)
p.e(0x4EF9); p.l(LOOP)

# M1, 128 KB: chunks of Z80 code scattered over 0x0100-0xEFFF with random reads, so nearly every step leaves the line
m = bytearray(R.randrange(256) for _ in range(0x20000))


def put(a, bs):
    m[a:a + len(bs)] = bytes(bs)


used = [(0, 0x100)]


def place(n):
    while True:
        a = R.randrange(0x100, (0x2000 if SND else 0x8000) - n)
        if all(a + n <= x or a >= y for x, y in used):
            used.append((a, a + n))
            return a


def ymw(port, reg, val):
    return [0x3E, reg, 0xD3, port, 0xE3, 0xE3, 0x3E, val, 0xD3, port + 1, 0xE3, 0xE3, 0xE3, 0xE3]


# ADPCM-A, all six channels, and ADPCM-B
snd = [ymw(6, 0x01, 0x3F)]
for ch in range(6):
    st = R.randrange(0, 0x400)
    snd += [ymw(6, 0x10 + ch, st & 255), ymw(6, 0x18 + ch, st >> 8), ymw(6, 0x20 + ch, (st + 40) & 255),
            ymw(6, 0x28 + ch, (st + 40) >> 8), ymw(6, 0x08 + ch, 0xDF)]
snd += [ymw(6, 0x00, 0x3F)]
snd += [ymw(4, 0x11, 0xC0), ymw(4, 0x12, 0x10), ymw(4, 0x13, 0x01), ymw(4, 0x14, 0x80), ymw(4, 0x15, 0x01),
        ymw(4, 0x19, 0x00), ymw(4, 0x1A, 0x60), ymw(4, 0x1B, 0xFF), ymw(4, 0x10, 0x80)]
snd += [ymw(4, 0x24, 0xF0), ymw(4, 0x25, 0x00), ymw(4, 0x26, 0xE0), ymw(4, 0x27, 0x3F)]

bodies = list(snd)
for i in range(60 if SND else 420):
    b = []
    for _ in range(R.randrange(1, 5)):
        k = R.randrange(100)
        if k < 55:
            a = R.choice((R.randrange(0x8000), R.randrange(0x8000, 0xF7FF)))
            b += [0x3A, a & 255, a >> 8, 0xA8, 0x47]                 # ld a,(nn); xor b; ld b,a
        elif k < 70:
            a = R.randrange(0xF800, 0xFF00)
            b += [0x78, 0x32, a & 255, a >> 8, 0x3A, a & 255, a >> 8]
        elif k < 78:
            w = R.randrange(4)
            b += [0x3E, R.randrange((0x80, 0x40, 0x20, 0x10)[w]), 0xDB, 0x08 + w]
        elif k < 84: b += [0x78, 0xD3, 0x0C]                          # reply
        elif k < 90: b += [0x21, R.randrange(256), R.randrange(0x80), 0x7E, 0x23, 0x86, 0x23, 0xAE, 0x47]
        elif k < 94: b += [0xC5, 0xF1, 0xF5, 0xC1]                    # push/pop
        elif k < 97: b += [0xDB, 0x04]                                # YM2610 status
        else: b += [0x07, 0x47, 0x04]
    bodies.append(b)
at = [place(len(b) + 3) for b in bodies]
for i, b in enumerate(bodies):
    nxt = at[i + 1] if i + 1 < len(bodies) else at[len(snd)]
    put(at[i], b + [0xC3, nxt & 255, nxt >> 8])
if 100 <= seed < 400 and not SND:                                                  # the Z80 runs random bytes (no HALT) instead
    m = bytearray(R.choice([x for x in range(256) if x != 0x76]) for _ in range(0x20000))
put(0, [0xF3, 0x31, 0xFC, 0xFF, 0xED, 0x56, 0x3E, 0x01, 0xD3, 0x08, 0xFB, 0xC3, at[0] & 255, at[0] >> 8])
put(0x38, [0xF5] + ymw(4, 0x27, 0x3F) + [0xF1, 0xFB, 0xED, 0x4D])
put(0x66, [0xF5, 0xDB, 0x00, 0xD3, 0x0C, 0xF1, 0xED, 0x45])


def hexw(name, words):
    with open('%s/%s.hex' % (out, name), 'w') as f:
        f.write('\n'.join('%04x' % x for x in words) + '\n')


if SND: sp.w[0xC000:0xE000] = [x * 0x101 for x in m[:0x2000]]
hexw('sp', sp.w)
hexw('p', p.w)
hexw('m1', [m[i] | m[i + 1] << 8 for i in range(0, len(m), 2)])
hexw('s1', [R.randrange(65536) for _ in range(0x10000)])
hexw('c', [R.randrange(65536) for _ in range(0x40000)])
hexw('v', [R.randrange(65536) for _ in range(0x20000)])
