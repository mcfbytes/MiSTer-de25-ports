#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The five MRAs of this core in de25/ put together from the real zips as Main does it, and compared, at the places that
# rtl/memory/seta_sdram_top.sv names for layout G, with the ROM places of MAME 0.289 (downtown.cpp).
# usage: tb/de25/setadowntown_mra.py [folder of the merged zips, else ./mame-roms] [folder for the images, outside a repository]
import os, re, sys, zipfile, xml.etree.ElementTree as ET
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
ZIPS = sys.argv[1] if len(sys.argv) > 1 else 'mame-roms'
def pair(o, *l): return [(n, o + (i >> 1) * 0x100000 + (i & 1), 2) for i, n in enumerate(l)]                      # even and odd bytes, 1 MB a pair
def small(o, *l): return [(n, o + (i >> 1) * 0x80000 + (i & 1), 2) for i, n in enumerate(l)]                      # the same with 512 KB a pair
def flat(o, step, *l): return [(n, o + i * step, 1) for i, n in enumerate(l)]
P, S, T, X, U = 0, 0x100000, 0x300000, 0x500000, 0x600000
# game: MRA, the number in downtown_board_cfg.sv, switches (SW with the MAME port's high byte first), chips (name, place, step)
GAMES = {
    'twineagl': ('TwinEagle', 4, 'BFF7', [('ua2-1', P, 1)] + small(S, 'ua2-4', 'ua2-3', 'ua2-6', 'ua2-5') + pair(T, 'ua2-8', 'ua2-7', 'ua2-10', 'ua2-9') +
                 flat(X, 0x80000, 'ua2-11', 'ua2-12') + flat(U + 0x6000, 0x2000, *['ua2-2'] * 5)),
    'metafox': ('MetaFox', 5, 'F1FF', small(P, 'p1003161', 'p1004162', 'up001002', 'up001001') + small(S, 'p1006163', 'p1007164', 'p1008165', 'p1009166') +
                pair(T, 'up001010', 'up001012', 'up001011', 'up001013') + flat(X, 0x80000, 'up001015', 'up001014') + flat(U + 0x6000, 0x2000, *['up001005'] * 5)),
    'arbalest': ('Arbalester', 6, 'FFFF', small(P, 'uk-001-003', 'uk-001-004') + small(S, 'uk001.06', 'uk001.07', 'uk001.08', 'uk001.09') +
                 pair(T, 'uk-001-010-t26', 'uk-001-012-t28', 'uk-001-011-t27', 'uk-001-013-t29') + flat(X, 0x80000, 'uk-001-015-t31', 'uk-001-014-t30') +
                 [('uk6005', U + 0x6000, 1), ('uk6005', U + 0xA000, 1), ('uk6005', U + 0xE000, 1, 0x2000)]),
    'calibr50': ('Caliber50', 7, 'FDFF', small(P, 'uh-002-001.3b', 'uh-002-004.11b', 'uh_001_003.9b', 'uh_001_002.7b') + pair(S, 'uh-001-006.2m', 'uh-001-007.4m', 'uh-001-008.5m', 'uh-001-009.6m') +
                 pair(T, 'uh-001-010.8m', 'uh-001-011.9m') + flat(X, 0x80000, 'uh-001-013.12m', 'uh-001-012.11m') + [('uh-001-005.17e', U + 0x4000, 1, 0x8000), ('uh-001-005.17e', U + 0xC000, 1)]),
    'tndrcade': ('Thundercade', 8, 'F77F', [('ua0-4.u19', 0, 2), ('ua0-2.u17', 1, 2), ('ua0-3.u18', 0x40000, 2), ('ua0-1.u16', 0x40001, 2)] +
                 flat(S, 0x40000, *('ua0-%s' % c for c in ('10.u12', '11.u13', '12.u14', '13.u15', '6.u8', '7.u9', '8.u10', '9.u11'))) + [('ua10-5.u24', U + 0x4000, 1, 0x8000), ('ua10-5.u24', U + 0xC000, 1)])}
bad = []
def ok(c, w):
    if not c: bad.append(w)
v = open('rtl/memory/seta_sdram_top.sv').read(); cfg = open('rtl/downtown/downtown_board_cfg.sv').read(); top = open('SetaDowntown.sv').read()
ok([int(re.search(r"BASE_%s_G\s*= 26'h(\w+);" % n, v)[1].replace('_', ''), 16) for n in ('GFX2', 'X1SND', 'SUB')] == [T, X, U], "layout G's places")
core = re.search(r'CONF_J1 "J1,([^;]*);"', top)[1].split(',')
for game, (mra, num, sw, chips) in GAMES.items():
    path = os.path.join(ZIPS, game + '.zip')
    if not os.path.exists(path): print('setadowntown_mra: NOT RUN, no', path); sys.exit(2)
    z = zipfile.ZipFile(path); crcs = {(i.CRC, i.filename): i for i in z.infolist()}; root = ET.parse('de25/%s.mra' % mra).getroot()
    def part(p):
        rep = int(p.get('repeat', '1'), 0)
        if not p.get('name'): return bytes.fromhex(''.join(p.text.split())) * rep
        i = crcs.get((int(p.get('crc'), 16), p.get('name'))); ok(i, p.get('name') + ' is not in the zip by this name and checksum')
        return (z.read(i) if i else b'')[:int(p.get('length', '0x1000000'), 0)] * rep
    img = bytearray()
    for e in root.find("rom[@index='0']"):
        if e.tag == 'part': img += part(e)
        elif e.tag == 'interleave':
            n = int(e.get('output')) // 8; ps = {p.get('map')[::-1].index('1'): part(p) for p in e}
            ok(sorted(ps) == list(range(n)) and len({len(p) for p in ps.values()}) == 1, 'an interleave has a gap')
            m = bytearray(n * len(ps[0]))
            for k, p in ps.items(): m[k::n] = p
            img += m
    ok(len(img) == 0x680000, '%s has %#x bytes' % (game, len(img))); seen = bytearray(len(img))
    for n, o, step, *l in chips:
        c = z.read(n)[:l[0] if l else None]; s = slice(o, o + len(c) * step, step); ok(img[s] == c, '%s: %s at %#x' % (game, n, o)); seen[s] = b'\1' * len(c)
        if S <= o < X: ok(any(len(set(c[i:i + 4096])) > 8 for i in range(0, 0x10000, 4096)), n + ' starts blank')
    ok(not any(b for b, s in zip(img, seen) if not s), game + ': a hole is not 0')
    order = [r.get('index') for r in root.findall('rom')]; ok(order == ['1', '0'], 'index 1 is not first')
    one = part(root.find("rom[@index='1']/part")); ok(one == bytes([num]) and re.search(r"DT_%s\s*= 5'd%d\b" % (game.upper(), num), cfg), 'the game byte')
    sp, pc = (int.from_bytes(img[i:i + 4], 'big') for i in (0, 4)); ok(pc % 2 == sp % 2 == 0 and 8 <= pc < 0xA0000 and len(set(img[pc:pc + 32])) > 6, "%s: the 68000's vector %08X" % (game, pc))
    sv = int.from_bytes(img[U + 0xFFFC:U + 0xFFFE], 'little')                              # 6000 to 7FFF and C000 to FFFF lie at the same places
    ok((0x6000 <= sv < 0x8000 or 0xC000 <= sv < 0xFFE0) and len(set(img[U + sv:U + sv + 32])) > 6, "%s: the 65C02's vector %04X" % (game, sv))
    ok(bytes.fromhex(root.find('switches').get('default').replace(',', '')) == bytes.fromhex(sw) + b'\xFF', game + ': the switches')
    for p in root.iter('dip'):
        b = [int(x) for x in p.get('bits').split(',')]; ids = p.get('ids').split(','); ok(len(ids) == 2 ** (b[-1] - b[0] + 1) and all(ids), 'the switch ' + p.get('name'))
    b = root.find('buttons'); names = b.get('names').split(','); used = [c for c, n in zip(core, names) if n != '-']
    ok(used == (core[:4] if game == 'calibr50' else core[:2]) + ['Start', 'Coin', 'Pause'] and len(b.get('default').split(',')) == len(used), game + ': the buttons')
    ok((root.find('nvram') is not None) == (game == 'calibr50'), game + ': the save file')
    print('%s: %#x bytes, game %d; the 68000 starts at %06X, the 65C02 at %04X' % (game, len(img), num, pc, sv))
    if len(sys.argv) > 2: open(os.path.join(sys.argv[2], game + '.bin'), 'wb').write(img)
for w in bad[:12]: print('FAIL', w)
print('setadowntown_mra: ' + ('FAIL (%d)' % len(bad) if bad else 'PASS')); sys.exit(1 if bad else 0)
