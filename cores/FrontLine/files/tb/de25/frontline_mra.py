#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/FrontLine.mra, TinStar.mra and WildWestern.mra put together from the real zips as Main does it, split at the addresses of
# rtl/rom_loader.sv (read from the text), and compared with the ROM places, screen turn and switches of MAME 0.289 (taitosj.cpp).
# usage: tb/de25/frontline_mra.py [folder of the merged zips, else ./mame-roms] [folder for the images, outside a repository]
import os, re, sys, zipfile, xml.etree.ElementTree as ET
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
ZIPS = sys.argv[1] if len(sys.argv) > 1 else 'mame-roms'
def run(pat, l, step): return [(pat % n, i * step) for i, n in enumerate(l)]
fm = run('aa1_%s', ('05.ic1', '06.ic2', '07.ic3', '08.ic6'), 0x2000); tm = run('a10-0%d.bin', (1, 2, 3, 4), 0x2000)
wm = run('ww%s.bin', ('01', '02d', '03d', '04d', '05d', '06d', '07'), 0x1000)
# MRA, turned (ROT270), 68705, the switches SWA, SWB, SWC, then the chips of main, bank, graphics, sound, PROM, 68705, E000
GAMES = {
    'frontlin': ('FrontLine', 1, 1, (0x7F, 0, 0xFF), fm, fm[:3] + [('aa1_09.ic7', 0x6000)], run('aa1_%s', ('01.ic4', '02.ic5', '03.ic9', '04.ic10'), 0x2000),
                 run('aa1_%s', ('11.ic70', '12.ic71'), 0x1000), 'eb16.ic22', 'aa1_13.ic24', 'aa1_10.ic8'),
    'tinstar': ('TinStar', 0, 1, (0x37, 0, 0xFD), tm, tm, run('a10-0%d.bin', (5, 6, 7, 8), 0x2000), [('a10-29.bin', 0), ('a10-10.bin', 0x2000)], 'eb16.22', 'a10-12', None),
    'wwestern': ('WildWestern', 1, 0, (0x7B, 0, 0xFF), wm, wm, run('ww%s.bin', ('08', '09', '10', '11', '12', '13'), 0x1000), [('ww14.bin', 0)], 'ww17', None, None)}
bad = []
def ok(c, w):
    if not c: bad.append(w)
v = open('rtl/rom_loader.sv').read(); top = open('Arcade-TaitoSJ.sv').read()
E = [int(x, 16) for x in re.findall(r"ioctl_addr < 'h(\w+)\)", v)]                       # the ends of the main CPU's, bank's, graphics', sound's, PROM's, 68705's part
ok(E == [0x8000, 0x10000, 0x18000, 0x1C000, 0x1C100, 0x1D000], 'the loader has other places: ' + ' '.join('%X' % x for x in E))
ok("mod_other[0]^status[2]" in top and 'no_rotate = mod_orientation | direct_video' in top, 'bit 0 of the game byte')
core = re.search(r'"J1,([^;]*);"', top)[1].split(',')
for game, (mra, turned, mcu, sw, *chips, prom, cpu, ext) in GAMES.items():
    path = os.path.join(ZIPS, game + '.zip')
    if not os.path.exists(path): print('frontline_mra: NOT RUN, no', path); sys.exit(2)
    z = zipfile.ZipFile(path); crcs = {(i.CRC, i.filename): i for i in z.infolist()}; root = ET.parse('de25/%s.mra' % mra).getroot(); start = len(bad)
    def part(p):
        rep = int(p.get('repeat', '1'), 0)
        if not p.get('name'): return bytes.fromhex(''.join(p.text.split())) * rep
        i = crcs.get((int(p.get('crc'), 16), p.get('name'))); ok(i, p.get('name') + ' is not in the zip by this name and checksum')
        return z.read(i) * rep if i else b''
    img = b''.join(part(p) for p in root.find("rom[@index='0']")); one = b''.join(part(p) for p in root.find("rom[@index='1']"))
    ok(len(img) == (0x1E000 if ext else 0x1D000 if mcu else 0x1C800), 'the image has %#x bytes' % len(img))
    ok(one == bytes([(mcu << 2) | (not turned)]), 'the game byte ' + one.hex())
    seen = bytearray(len(img))
    for n, o in [(n, b + o) for b, l in zip([0] + E, chips) for n, o in l] + [(prom, E[3])] + ([(cpu, 0x1C800)] if mcu else []) + ([(ext, E[5])] if ext else []):
        c = z.read(n); ok(img[o:o + len(c)] == c, '%s at %#x' % (n, o)); seen[o:o + len(c)] = b'\1' * len(c)
        if E[1] <= o < E[2]: ok(len(set(c[:512])) > 4, n + ' starts blank')
    ok(all(b == 0xFF for b, s in zip(img, seen) if not s), 'a hole is not FF')
    # both Z80s start at 0: the first opcodes, and no jump out of the ROM; the 68705's vector is the last word of its 2 KB
    def z80(base, size, who):
        a = 0
        for _ in range(12):
            op = img[base + a]; w = img[base + a + 1] | img[base + a + 2] << 8
            if op == 0xC3: a = w; ok(a < size, '%s jumps to %04X' % (who, a)); return a if a < size else 0
            if op == 0xED: a += 2
            elif op in (0x31, 0x21, 0x11, 0x01, 0x32, 0x3A): a += 3
            elif op in (0x3E, 0x06, 0xD3): a += 2
            elif op in (0xF3, 0xAF, 0x00): a += 1
            else: ok(a, '%s starts with %02X' % (who, op)); return a
        return a
    m, s = z80(0, 0x8000, 'the main CPU'), z80(E[2], 0x4000, 'the sound CPU')
    vec = int.from_bytes(img[0x1CFFE:0x1D000], 'big') if mcu else 0
    if mcu: ok(0x80 <= vec < 0x784, "the 68705's reset vector %04X" % vec)
    d = bytes.fromhex(root.find('switches').get('default').replace(',', '')); ok(tuple(d[1:4]) == sw and len(d) == 4, 'the switches ' + d.hex())
    for p in root.iter('dip'):
        b = [int(x) for x in p.get('bits').split(',')]; ok(len(p.get('ids').split(',')) == 2 ** (b[-1] - b[0] + 1) and 8 <= b[0], 'the switch ' + p.get('name'))
    names = root.find('buttons').get('names').split(','); used = [n for n in names if n != '-']; dflt = root.find('buttons').get('default').split(',')
    want = ['Button 1', 'Button 2', 'Coin A', 'Start 1P', 'Gun Right', 'Gun Left', 'Gun Down', 'Gun Up']
    ok([c for c, n in zip(core, names) if n != '-'] == want and len(names) == len(core) and dflt == 'R,L,Select,Start,A,Y,B,X'.split(','), 'the buttons')
    print('%s: %#x bytes, game byte %s; the main Z80 gets to %04X, the sound Z80 to %04X%s' % (game, len(img), one.hex(), m, s, ', the 68705 starts at %03X' % vec if mcu else ''))
    if len(sys.argv) > 2: open(os.path.join(sys.argv[2], game + '.bin'), 'wb').write(img)
for w in bad[:8]: print('FAIL', w)
print('frontline_mra: ' + ('FAIL (%d)' % len(bad) if bad else 'PASS')); sys.exit(1 if bad else 0)
