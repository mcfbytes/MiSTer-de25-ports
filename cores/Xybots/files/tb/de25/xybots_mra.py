#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/Xybots.mra put together from the real zip as Main does it, and compared, region by region at the bases that
# rtl/mem/xybots_rom_loader.sv names, with the ROM places of MAME 0.289 (xybots.cpp).
# usage: tb/de25/xybots_mra.py [folder of the merged zips, else ./mame-roms] [file for the image, outside a repository]
import os, re, sys, zipfile, xml.etree.ElementTree as ET
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
ZIP = os.path.join(sys.argv[1] if len(sys.argv) > 1 else 'mame-roms', 'xybots.zip')
if not os.path.exists(ZIP): print('xybots_mra: NOT RUN, no', ZIP); sys.exit(2)
z = zipfile.ZipFile(ZIP); crcs = {i.CRC: i for i in z.infolist()}; root = ET.parse('de25/Xybots.mra').getroot(); bad = []
def ok(c, w):
    if not c: bad.append(w)
def part(p):
    rep = int(p.get('repeat', '1'), 0)
    if not p.get('name'): return bytes.fromhex(''.join(p.text.split())) * rep
    i = crcs.get(int(p.get('crc'), 16)); ok(i and i.filename == p.get('name'), p.get('name') + ' is not in the zip by this name and checksum')
    return z.read(i) * rep if i else b''
img = bytearray()
for e in root.find("rom[@index='0']"):
    if e.tag == 'part': img += part(e)
    elif e.tag == 'interleave':
        n = int(e.get('output')) // 8; ps = {p.get('map')[::-1].index('1'): part(p) for p in e}
        ok(sorted(ps) == list(range(n)) and len({len(p) for p in ps.values()}) == 1, 'an interleave has a gap')
        m = bytearray(n * len(ps[0]))
        for k, p in ps.items(): m[k::n] = p
        img += m
v = open('rtl/mem/xybots_rom_loader.sv').read()
B = {n: int(x, 16) for n, x in re.findall(r"localparam \[26:0\] (\w+)\s*= 27'h(\w+);", v)}
ok(len(img) == B['END_STREAM'], 'the image has %#x bytes' % len(img))
PLACES = {'BASE_PROG': [('2112.17cd', 0, 2), ('2113.19cd', 1, 2), ('2114.17b', 0x20000, 2), ('2115.19b', 0x20001, 2)], 'BASE_SND': [('1116.2k', 0, 1)],
          'BASE_TILES': [('2102.12l', 0, 1), ('2102.12l', 0x8000, 1), ('2103.11l', 0x10000, 1), ('2117.8l', 0x30000, 1)],
          'BASE_SPR': [(n, i << 16, 1) for i, n in enumerate(('1105.2e', '1106.2ef', '1107.2f', '1108.2fj', '1109.2jk', '1110.2k', '1111.2l'))],
          'BASE_CHARS': [('1101.5c', 0, 1)]}
seen = bytearray(len(img))
for base, l in PLACES.items():
    for n, o, step in l:
        c = z.read('136054-' + n); s = slice(B[base] + o, B[base] + o + len(c) * step, step)
        ok(img[s] == c, '%s at %s + %#x' % (n, base, o)); seen[s] = b'\1' * len(c)
        if base in ('BASE_TILES', 'BASE_SPR', 'BASE_CHARS'): ok(len(set(c[:4096])) > 1, n + ' starts blank')
ok(all(b == 0xFF for b, s in zip(img, seen) if not s), 'a hole is not FF')
ok(img.count(0xFF, B['BASE_EEPROM']) == 0x200, 'the EEPROM is not blank')
sp, pc = (int.from_bytes(img[i:i + 4], 'big') for i in (0, 4))
ok(pc % 2 == 0 and 0x400 <= pc < 0x30000 and len(set(img[pc:pc + 32])) > 8, "the 68000's reset vector %08X" % pc); ok(sp % 2 == 0, "the 68000's stack %08X" % sp)
sv = int.from_bytes(img[B['BASE_SND'] + 0xFFFC:B['BASE_SND'] + 0xFFFE], 'little')       # the 6502 sees 4000 to FFFF at the same offsets, 3000 to 3FFF banked
ok(sv >= 0x4000 and len(set(img[B['BASE_SND'] + sv:B['BASE_SND'] + sv + 32])) > 8, "the 6502's reset vector %04X" % sv)
nv = root.find('nvram'); ok(nv is not None and (nv.get('index'), nv.get('size')) == ('2', '512'), 'the saved EEPROM')
b = root.find('buttons'); core = re.search(r'"J1,([^;]*);"', open('Arcade-Xybots.sv').read())[1]
ok(b.get('names') == core and len(b.get('default').split(',')) == len(core.split(',')), 'the buttons')
if len(sys.argv) > 2: open(sys.argv[2], 'wb').write(img)
for w in bad[:8]: print('FAIL', w)
print('xybots_mra: %s, %#x bytes, 68000 starts at %06X with its stack at %06X, 6502 at %04X' % ('FAIL (%d)' % len(bad) if bad else 'PASS', len(img), pc, sp, sv)); sys.exit(1 if bad else 0)
