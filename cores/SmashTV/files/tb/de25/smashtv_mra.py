#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/SmashTV.mra and TotalCarnage.mra put together from the real zips as Main does it, sent through rtl/smashtv_rom_loader.sv's rules
# (its constants are read from the text), and the SDRAM compared with the regions of MAME 0.289 (midyunit.cpp, init_gfxrom).
# usage: tb/de25/smashtv_mra.py [folder of the merged zips, else ./mame-roms] [folder for the images, outside a repository: smashtv0, smashtv1, ...]
import os, re, sys, zipfile, zlib, xml.etree.ElementTree as ET
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
ZIPS = sys.argv[1] if len(sys.argv) > 1 else 'mame-roms'
G, P = '%s_game_rom_u%d.u%d', '%s_sound_rom_u%d.u%d'
GAMES = {       # MRA, TOTCARN, program size, graphics chips by plane pair, sound region with its chips, samples
    'smashtv': ('SmashTV', 0, 0x40000, 'smash_tv', ((111, 112, 113), (95, 96, 97), (106, 107, 108)), 0x90000,
                ((4, 0x10000), (4, 0x20000), (19, 0x30000), (19, 0x40000), (20, 0x50000), (20, 0x60000)), ()),
    'totcarn': ('TotalCarnage', 1, 0x80000, 'total_carnage', ((111, 112, 113, 114), (95, 96, 97, 98), (106, 107, 108, 109)), 0x50000,
                ((3, 0x10000), (3, 0x30000)), ((12, 0), (12, 0x40000), (13, 0x80000), (13, 0xC0000)))}
bad = []
def ok(c, w):
    if not c: bad.append(w)

def images(root, z):            # what Main sends: index -> bytes
    crcs = {i.CRC: i for i in z.infolist()}; out = {}
    def part(p):
        rep = int(p.get('repeat', '1'), 0)
        if not p.get('name'): return bytes.fromhex(''.join(p.text.split())) * rep
        i = crcs.get(int(p.get('crc'), 16))
        ok(i and i.filename == p.get('name'), p.get('name') + ' is not in the zip by this name and checksum')
        return z.read(i) * rep if i else b''
    for r in root.findall('rom'):
        b = bytearray()
        for e in r:
            if e.tag == 'part': b += part(e)
            elif e.tag == 'interleave':
                n = int(e.get('output')) // 8; ps = {p.get('map')[::-1].index('1'): part(p) for p in e}
                ok(sorted(ps) == list(range(n)) and len({len(p) for p in ps.values()}) == 1, 'an interleave has a gap')
                m = bytearray(n * len(ps[0]))
                for k, p in ps.items(): m[k::n] = p
                b += m
        out[int(r.get('index'))] = bytes(b)
    return out

SPREAD = [bytes((b >> 2 * k & 3) for b in range(256)) for k in range(4)]
def pixels(a, b, c):            # one byte per pixel from three plane pairs
    out = bytearray(4 * len(a))
    for k, t in enumerate(SPREAD):
        n = [int.from_bytes(x.translate(t), 'little') for x in (a, b, c)]
        out[k::4] = (n[0] | n[1] << 2 | n[2] << 4).to_bytes(len(a), 'little')
    return bytes(out)

v = open('rtl/smashtv_rom_loader.sv').read()
def const(n, tot):
    m = re.search(r"localparam \[[0-9:]+\] %s\s*= (?:TOTCARN \? \d+'h(\w+)\s*: )?\d+'h(\w+);" % n, v)
    return int(m[1] if tot and m[1] else m[2], 16)

for game, (mra, tot, prog, label, planes, slen, snd, oki) in GAMES.items():
    path = os.path.join(ZIPS, game + '.zip')
    if not os.path.exists(path): print('smashtv_mra: NOT RUN, no', path); sys.exit(2)
    z = zipfile.ZipFile(path); root = ET.parse('de25/%s.mra' % mra).getroot(); im = images(root, z)
    def chip(pat, u):           # by the place on the board; the parent set's files are not in a folder
        n = [f for f in z.namelist() if '/' not in f and f.endswith(pat % (label, u, u))]
        ok(len(n) == 1, 'chip u%d' % u); return z.read(n[0])
    # MAME's regions
    main = bytearray(prog); main[0::2] = chip(G, 105); main[1::2] = chip(G, 89)
    gfx = pixels(*(b''.join(chip(G, u) for u in p) for p in planes))
    # the loader
    hdr, pb, gb = (const(n, tot) for n in ('HDR_BYTES', 'PROG_BYTES', 'GFX_BASE'))
    ok(pb == gb == prog, "the loader's program size")
    ok(sorted(im) == [0, 1] + [2] * tot, 'the indexes'); i0 = im[0][hdr:]; g = i0[gb:]
    if hdr: ok(im[0][2] == 0, 'the game number in the header')
    mem = bytearray(0xC80000)
    def put(word, data):
        ok(not any(mem[2 * word:2 * word + len(data)]), 'two images on one place'); mem[2 * word:2 * word + len(data)] = data
    put(0, i0[:pb]); put(const('GFX_WORD_BASE', tot), pixels(g[0::4], g[1::4], g[2::4])); put(const('SND_WORD_BASE', tot), im[1])
    if tot: put(const('OKI_WORD_BASE', tot), im[2])
    # compare
    ok(len(im[0]) == hdr + prog + len(gfx), 'index 0 is %#x bytes' % len(im[0])); ok(len(im[1]) == slen, 'index 1 is %#x bytes' % len(im[1]))
    ok(mem[:prog] == main, 'the program'); a = 2 * const('GFX_WORD_BASE', tot); ok(mem[a:a + len(gfx)] == gfx, 'the graphics')
    s = 2 * const('SND_WORD_BASE', tot)
    for u, o in snd: c = chip(P, u); ok(mem[s + o:s + o + len(c)] == c, 'sound chip u%d at %#x' % (u, o))
    for u, o in oki: c = chip(P, u); k = 2 * const('OKI_WORD_BASE', tot) + o; ok(mem[k:k + len(c)] == c, 'samples u%d at %#x' % (u, o))
    # the processors' starts. TMS34010: bit address FFFFFFE0, the ROM ends at the top of the address space
    vec = int.from_bytes(main[-4:], 'little'); off = prog - ((1 << 32) - vec >> 3)
    ok(vec % 16 == 0 and 0 <= off < prog - 64, 'the reset vector %08X' % vec)
    ok(0 <= off and len(set(main[off:off + 32])) > 8, 'nothing at the reset vector')
    # 6809: the CVSD board starts in bank 0, 8000-FFFF at 0x10000; the ADPCM board has C000-FFFF at 0x4C000
    top = s + (0x50000 if tot else 0x18000); sv = int.from_bytes(mem[top - 2:top], 'big')
    ok(sv >= (0xC000 if tot else 0x8000), "the 6809's reset vector %04X" % sv)
    code = mem[top - 0x10000 + sv:top - 0x10000 + sv + 16]; ok(len(set(code)) > 6, "nothing at the 6809's reset vector")
    blank = sum(not any(gfx[i:i + 4096]) for i in range(0, len(gfx), 4096)); ok(blank * 4 < len(gfx) // 4096, 'the graphics are blank')
    # the pads: one default for each used button, in the core's own order
    names = root.find('buttons').get('names').split(','); core = re.search(r'"J1,([^;]*);"', open('Arcade-%s.sv' % mra).read())[1].split(',')
    ok(names == core and len(root.find('buttons').get('default').split(',')) == len(names), 'the buttons')
    print('%s: %#x + %s bytes; TMS34010 starts at %08X, 6809 at %04X; %d of %d graphics pages blank' % (game, len(im[0]), ' + '.join('%#x' % len(im[i]) for i in sorted(im) if i), vec, sv, blank, len(gfx) // 4096))
    if len(sys.argv) > 2:
        for i, b in im.items(): open(os.path.join(sys.argv[2], game + str(i)), 'wb').write(b)
for b in bad[:8]: print('FAIL', b)
print('smashtv_mra: ' + ('FAIL (%d)' % len(bad) if bad else 'PASS')); sys.exit(1 if bad else 0)
