#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A Z80 program of our own in place of every machine's monitor, for tb/de25/sharpmz_lock.sh: it copies itself to RAM and
# then uses memory, video RAM, the 8255 and 8253, sound, ports, floppy, Quick Disk and printer at random for ever.
# The disk has random data in sectors of 512 bytes (odd seeds; each lies in two blocks of the image) or 256.
# usage: python3 -I tb/de25/sharpmz_prog.py SEED OUT.mif OUT.mzf OUT.dsk   (.mif: the monitor ROMs; .mzf: random data)
import random
import sys

seed, mif, mzf, dsk = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
R = random.Random(seed)
# model: first 2 KB banks of its monitors (40 and 80 columns), RAM the program runs in, floppy ('W' chip at D8, 'K' MZ-80FIO), kind
MODELS = dict(mz80k=((0, 2), 0x4000, 'K', 'k'), mz80c=((7, 9), 0x4000, 'K', 'k'), mz1200=((14, 16), 0x4000, 'K', 'k'), mz80a=((21, 23), 0x4000, 'W', 'k'),
              mz700=((28, 30), 0x4000, 'W', '7'), mz1500=((35,), 0x4000, 'W', '15'), mz800=((56,), 0x4000, 'W', '8'),
              mz80b=((42, 43), 0x9000, 'W', 'b'), mz2000=((47, 48), 0x9000, 'W', 'b'))


class Asm:
    def __init__(s, org):
        s.org, s.b, s.lab, s.fix = org, bytearray(), {}, []

    def __call__(s, *x):
        for v in x:
            if isinstance(v, str):
                k, n = v[0], v[1:]
                s.fix.append((len(s.b), k, n))
                s.b += b'\0' * (1 if k == '>' else 2)
            else:
                s.b.append(v & 255)

    def l(s, n):
        s.lab[n] = s.org + len(s.b)

    def done(s):
        for at, k, n in s.fix:
            if k == '>':
                d = s.lab[n] - (s.org + at + 1)
                assert -128 <= d < 128, (n, d)
                s.b[at] = d & 255
            else:
                s.b[at:at + 2] = s.lab[n].to_bytes(2, 'little')
        return bytes(s.b)


def program(org, fdc, kind):
    a = Asm(org)
    seedw = R.randrange(1, 65536)
    a(0x21, seedw, seedw >> 8, 0x22, '=rs')                                     # the generator's state
    a(0xAF, 0x32, '=sum', 0x32, '=cnt')
    if kind == 'b':
        a(0x3E, 0x0F, 0xD3, 0xE9)                                                  # PIO port A is an output: bit 7 brings in the video RAM
    a.l('loop')
    if kind == 'b':
        a(0xCD, '=rnd', 0xF6, 0x80, 0xE6, 0xBF, 0xD3, 0xE8)
    # one byte of video RAM and one of colour or graphics: write, read back
    vbase = 0xD0 if kind != 'b' else 0xD0
    a(0xCD, '=rnd', 0x6F, 0xCD, '=rnd', 0xE6, 0x0F, 0xF6, vbase, 0x67, 0xCD, '=rnd', 0x77, 0x7E, 0xCD, '=add')
    # 64 bytes from the ROM to text or colour
    a(0xCD, '=rnd', 0x6F, 0xCD, '=rnd', 0xE6, 0x07, 0x67, 0xCD, '=rnd', 0x5F, 0xCD, '=rnd', 0xE6, 0x0B, 0xF6, vbase, 0x57, 0x01, 64, 0, 0xED, 0xB0)
    # 40 bytes from anywhere to a buffer, and their sum
    a(0xCD, '=rnd', 0x6F, 0xCD, '=rnd', 0xE6, 0x7F, 0x67, 0x11, '=buf', 0x01, 40, 0, 0xED, 0xB0)
    a(0x21, '=buf', 0x06, 40)
    a.l('s1'); a(0x7E, 0xCD, '=add', 0x23, 0x10, '>s1')
    # the 8255 and 8253 page (on the MZ-80B it is RAM)
    a(0xCD, '=rnd', 0xE6, 0x07, 0x6F, 0x26, 0xE0, 0xFE, 1, 0x28, '>nowr', 0xFE, 3, 0x20, '>wr', 0xCD, '=rnd', 0xE6, 0x0F, 0x77, 0x18, '>nowr')
    a.l('wr'); a(0xCD, '=rnd', 0x77)
    a.l('nowr'); a(0xCD, '=rnd', 0xE6, 0x07 if kind == 'k' else 0x0F,   # E00C swaps the MZ-80A's ROM away
      0x6F, 0x26, 0xE0, 0x7E, 0xCD, '=add')
    # a port of the table: written with a random byte, then read
    a(0xCD, '=rnd', 0xE6, 0x1F, 0x4F, 0x06, 0, 0x21, '=ports', 0x09, 0x4E, 0xCD, '=rnd', 0x47, 0xCD, '=rnd', 0xED, 0x79, 0xED, 0x78, 0xCD, '=add')
    # interrupts for a moment (mode 1 comes to the ROM's 0038)
    if kind not in ('b',):
        a(0xED, 0x56, 0xFB, 0, 0, 0, 0, 0xF3)
    a(0x21, '=cnt', 0x34, 0x7E, 0xE6, 0x1F, 0xC2, '=loop')
    a(0xCD, '=disk', 0xCD, '=show', 0xC3, '=loop')
    a.l('rnd')                                                                   # A = the next byte
    a(0xE5, 0x2A, '=rs', 0x7C, 0x0F, 0x7D, 0x1F, 0xAC, 0x67, 0x7D, 0x1F, 0x7C, 0x1F, 0xAD, 0x6F, 0xAC, 0x67, 0x22, '=rs', 0x7D, 0xE1, 0xC9)
    a.l('add')                                                                   # the running sum
    a(0xE5, 0x21, '=sum', 0x86, 0x07, 0x77, 0xE1, 0xC9)
    a.l('show')
    a(0x3A, '=sum', 0x32, 0x00, 0xD0, 0x32, 0x40, 0x4F if org == 0x4000 else 0x9F, 0xC9)
    a.l('disk')
    if fdc == 'W':
        a(0x3E, 0x84, 0xD3, 0xDC, 0xCD, '=rnd', 0xE6, 1, 0xD3, 0xDD)               # motor, drive 0, side
        a(0x3E, 0xFC, 0xD3, 0xD8, 0xCD, '=ready')                                  # RESTORE (the bus is inverted)
        a(0xCD, '=rnd', 0xE6, 0x1F, 0x2F, 0xD3, 0xDB, 0x3E, 0xE4, 0xD3, 0xD8, 0xCD, '=ready')   # SEEK 0-31
        for wr in (0, 1, 0):
            a(0xCD, '=rnd', 0xE6, 0x07, 0x3C, 0x2F, 0xD3, 0xDA, 0x3E, 0x5F if wr else 0x7F, 0xD3, 0xD8, 0x01, 0, 0)
            t = 'd%d' % len(a.b)
            a.l(t)                                                                # until not busy or about 65000 turns: a byte at each DRQ
            a(0xDB, 0xD8, 0x2F, 0x57, 0xE6, 2, 0x28, '>%sn' % t)
            if wr:
                a(0xCD, '=rnd', 0xD3, 0xDB)
            else:
                a(0xDB, 0xDB, 0xCD, '=add', 0x3A, '=got', 0x3C, 0x32, '=got')
            a.l(t + 'n'); a(0x0B, 0x78, 0xB1, 0x28, '>%se' % t, 0x7A, 0x0F, 0xDA, '=' + t)
            a.l(t + 'e'); a(0xDB, 0xD8, 0xCD, '=add')
        a(0xC9)
        a.l('ready'); a(0x01, 0, 0x20)
        a.l('r1'); a(0x0B, 0x78, 0xB1, 0xC8, 0xDB, 0xD8, 0x2F, 0x0F, 0x38, '>r1', 0xC9)
    else:
        a(0x01, 0xF8, 0x0C, 0xED, 0x78)                                            # IN A,(C): motor, drive 0
        a(0xCD, '=rnd', 0xE6, 0x1F, 0xD3, 0xF9, 0xCD, '=rnd', 0xE6, 0x87, 0x3C, 0xD3, 0xF8)   # track 0-31, side, sector 1-8
        a(0x3E, 0x70, 0xD3, 0xFA, 0x11, 0, 0x20)                                   # seek and read on, until sector 16 or the time is up
        a.l('k1'); a(0xDB, 0xF9, 0x0F, 0x30, '>k2', 0xDB, 0xFB, 0xCD, '=add')
        a.l('k2'); a(0x1B, 0x7A, 0xB3, 0x20, '>k1', 0xDB, 0xFA, 0xCD, '=add', 0xC9)
    a.l('ports')
    snd, prn, qd = [0xF2, 0xF3, 0xE9], [0xFE, 0xFF], [0xF4, 0xF5, 0xF6, 0xF7]
    t = {'k': [0xF0, 0xC0, 0xFD] + ([0xF8, 0xF9, 0xFB] if fdc == 'K' else [0xDA, 0xDB]),
         '7': snd + prn + [0xE1, 0xE2, 0xE3, 0xE4, 0xDA, 0xDB, 0xDF, 0xD9],
         '15': snd + prn + qd + [0xE1, 0xE3, 0xE4, 0xE5, 0xE6, 0xF0, 0xF1, 0xDA, 0xDB],
         '8': snd + prn + qd + [0xCC, 0xCD, 0xCE, 0xCF, 0xE1, 0xE3, 0xE4, 0xEA, 0xEB, 0xFC, 0xFD, 0xF0, 0xF1, 0xD4, 0xD5, 0xD7],
         'b': [0xE4, 0xE5, 0xE6, 0xE7, 0xEA, 0xF4, 0xF5, 0xF6, 0xF7, 0xDA, 0xDB]}[kind]
    a(*[R.choice(t) for _ in range(32 - len(t))], *t)
    a.l('rs'); a(0, 0)
    a.l('sum'); a(0)
    a.l('cnt'); a(0)
    a.l('got'); a(0)
    a.l('buf'); a(*[0] * 40)
    return a.done()


rom = bytearray(131072)
for banks, org, fdc, kind in MODELS.values():
    p = program(org, fdc, kind)
    assert len(p) < 0x700
    boot = bytes([0xF3, 0x31, 0x00, (org >> 8) + 0xF, 0x21, 0x80, 0, 0x11, 0, org >> 8, 0x01, 0, 7, 0xED, 0xB0, 0xC3, 0, org >> 8])
    for bank in banks:
        off = bank * 2048
        rom[off:off + len(boot)] = boot
        rom[off + 0x38] = 0xC9                                                    # RET with interrupts off: at most one a turn
        rom[off + 0x66:off + 0x68] = b'\xED\x45'
        rom[off + 0x80:off + 0x80 + len(p)] = p
with open(mif, 'w') as f:
    f.write('DEPTH = 131072;\nWIDTH = 8;\nADDRESS_RADIX = HEX;\nDATA_RADIX = HEX;\nCONTENT BEGIN\n')
    for i in range(0, len(rom), 16):
        f.write('%05x: %s;\n' % (i, ' '.join('%02x' % b for b in rom[i:i + 16])))
    f.write('END;\n')
n = 48000
open(mzf, 'wb').write((bytes([1]) + b'RANDOM\r'.ljust(17, b'\r') + n.to_bytes(2, 'little') + bytes(4)).ljust(128, b'\0') + R.randbytes(n))

SPT, SIZE, CODE, CYL = (9, 512, 2, 40) if seed & 1 else (16, 256, 1, 35)
tsize = 0x100 + SPT * SIZE
d = bytearray(b'EXTENDED CPC DSK File\r\nDisk-Info\r\n'.ljust(0x22, b'\0') + b'SharpMZ'.ljust(14, b'\0'))
d += bytes([CYL, 2, 0, 0]) + bytes([-(-tsize // 256)] * (CYL * 2))
d = d.ljust(0x100, b'\0')
for t in range(CYL * 2):
    i = b'Track-Info\r\n'.ljust(16, b'\0') + bytes([t >> 1, t & 1, 0, 0, CODE, SPT, 0x4E, 0xE5])
    i += b''.join(bytes([t >> 1, t & 1, s + 1, CODE, 0, 0]) + SIZE.to_bytes(2, 'little') for s in range(SPT))
    d += (i.ljust(0x100, b'\0') + R.randbytes(SPT * SIZE)).ljust(-(-tsize // 256) * 256, b'\0')
open(dsk, 'wb').write(d)
