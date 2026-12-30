#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/NARC.mra put together with made-up chips and read as this core reads it: lengths and byte order against rtl/narc_rom_loader.sv,
# and each sound address against the decoder of the other NARC core (cores/narc/hdl/jtnarc_sndmain.v, jtnarc_sndsub.v), chip by chip.
# usage: tb/de25/narc_mra.py [MRA]
import os, re, sys, xml.etree.ElementTree as ET
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
root = ET.parse(sys.argv[1] if len(sys.argv) > 1 else 'de25/NARC.mra').getroot()
bad = []

def ok(c, w):
    if not c: bad.append(w)

size = lambda u: 0x20000 if u in ('u42', 'u24', 'u41', 'u23') else 0x10000      # the program's chips; the others hold 64 KB
def part(p):                    # a list of (chip, offset), or (None, byte) for literal bytes
    if p.get('name'):
        u = p.get('name').rsplit('.', 1)[1]
        return [(u, i) for i in range(size(u))]
    return [(None, int(x, 16)) for x in p.text.split()] * int(p.get('repeat', '1'), 0)

def image(ix):
    out = []
    for e in root.find("rom[@index='%d']" % ix):
        if e.tag == 'part': out += part(e)
        elif e.tag == 'interleave':
            n = int(e.get('output')) // 8; ps = {p.get('map')[::-1].index('1'): part(p) for p in e}
            ok(sorted(ps) == list(range(n)), 'an interleave has a gap')
            for row in zip(*(ps[k] for k in range(n))): out += row
    return out

r0, r1 = image(0), image(1)
ok(len(r0) == 0x10 + 0x80000 + 0x3C0000, 'index 0 is %#x bytes' % len(r0))
ok(len(r1) == 0x120000, 'index 1 is %#x bytes, the sound board stays in reset' % len(r1))
ok(all(u is None for u, _ in r0[:16]) and r0[16] == ('u42', 0) and r0[17] == ('u24', 0) and r0[0x40010] == ('u41', 0), 'the program')
ok([u for u, _ in r0[0x80010:0x80014]] == ['u94', 'u76', 'u58', 'u40'] and len({u for u, _ in r0[0x80010:]}) == 60, 'the graphics')
v = open('rtl/snd/narc_sound.sv').read()
ok("SOUND_BANKED_BASE = 20'h10000" in v and re.search(r"SOUND_UPPER_BASE\s*=\s*20'h8c000", v, re.I), 'the bases in narc_sound.sv')
n = 0
for base, chips in ((0, ['u4', 'u5'] * 2), (0x90000, ['u35', 'u36', 'u37', 'u38'])):
    for bank in range(16):
        for a in list(range(0x4000, 0x10000, 0x7F)) + [0xFFFF]:
            top = a >> 14 == 3
            here = 0x8C000 + (a & 0x3FFF) if top else \
                0x10000 + ((bank & 1) << 15) + ((bank >> 3) << 16) + ((bank >> 1 & 3) << 17) + a - 0x4000
            chip, a15 = (3, 1) if top else (bank >> 1 & 3, bank & 1)
            there = (chips[chip], a15 << 15 | (a >> 15) << 14 | a & 0x3FFF)
            got = r1[base + here] if base + here < len(r1) else None
            if base == 0 and not top and chip < 2: continue      # MAME's region is empty there; the other core shows u4 and u5 again
            ok(got == there, 'bank %x, address %04x: %s, not %s' % (bank, a, got, there)); n += 1
nv = root.find('nvram')
ok(nv is not None and nv.get('index') == '3' and nv.get('size') == '32768', 'the CMOS RAM')
for b in bad[:6]: print('FAIL', b)
print('narc_mra: %s, %d sound addresses' % ('FAIL (%d)' % len(bad) if bad else 'PASS', n)); sys.exit(1 if bad else 0)
