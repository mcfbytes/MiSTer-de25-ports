# SPDX-License-Identifier: GPL-3.0-or-later
"""iigs_lock.sh's text and data: iigs_lock.py OUT SEED
OUT/up, OUT/a5   the core's Verilog without and with MISTER_DE25, resolved here, so that both sides read the same sys/ files
OUT/rom.hex, romf.hex   a 256 KB ROM3 of our own: a random 65C816 program, no Apple code; the second leaves alone the switches
                 that hold an accelerated machine at its slow speed (disks, slots, speaker, paddles, beam counters)
OUT/twgs_rom.hex   a TransWarp GS ROM of our own that starts the same program
OUT/d35.hex, d525.hex   two small WOZ2 images with random tracks"""
import os, random, re, sys
sys.path[:0] = ['de25/tools']
import qfiles
O, SEED = sys.argv[1], int(sys.argv[2])
files = [x.value for x in qfiles.parse('Apple-IIgs_DE25.qsf') if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
core = [f for f in files if f.startswith('rtl/') or f == 'Apple-IIgs.sv']
shared = [f for f in files if f in ('sys/video_freak.sv', 'sys/video_mixer.sv', 'sys/video_freezer.sv', 'sys/gamma_corr.sv',
                                    'sys/scandoubler.v', 'sys/hq2x.sv', 'sys/iir_filter.v', 'sys/math.sv')]
assert len(shared) == 8, shared


def evaluate(text, de25):
    out, stack = [], []
    for line in text.splitlines(keepends=True):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in ('ifdef', 'ifndef'):
                ours = name == 'MISTER_DE25'
                stack.append([de25 == (k == 'ifdef')] if ours else None)
            else:
                ours = stack[-1] is not None
                if ours and k == 'else': stack[-1][0] = not stack[-1][0]
                if k == 'endif': stack.pop()
        if not ours and all(s is None or s[0] for s in stack): out.append(line)
    return ''.join(out)


for side in ('up', 'a5'):
    lst = []
    for f in core:
        t = evaluate(open(f, encoding='latin1', newline='').read().replace('\r', ''), side == 'a5').replace('VERILATOR', 'IIGS_VERILATOR_OFF').replace('"rtl/roms/twgs_rom.hex"', '"%s/twgs_rom.hex"' % O)
        t = re.sub(r'\$display\s*\((?:[^()"]|"(?:[^"\\]|\\.)*"|\((?:[^()"]|"(?:[^"\\]|\\.)*"|\((?:[^()]|\([^()]*\))*\))*\))*\)\s*;', ';', t)
        p = '%s/%s/%s' % (O, side, f)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, 'w', encoding='latin1', newline='').write(t)
        lst.append(p)
    if side == 'a5': lst += ['de25/rtl/ram_a5.sv', 'de25/rtl/bram_a5.sv', 'de25/rtl/mlab_a5.sv', 'de25/rtl/pll.sv', 'sys/de25/de25_sdram_clk.sv']
    open('%s/%s.f' % (O, side), 'w').write('\n'.join(lst + shared) + '\n')

# ---- the program ----
FAST = False
R = random.Random(SEED)
rom = bytearray(0x40000)
def put(bank, ad, b): rom[(bank - 0xFC) * 0x10000 + ad:(bank - 0xFC) * 0x10000 + ad + len(b)] = bytes(b)
def r8(): return R.randrange(256)
def lng(a): return [a & 255, a >> 8 & 255, a >> 16]
def anywhere(write):
    k = R.random()
    if FAST and k >= .78:
        while True:
            a = R.randrange(0x80)
            if a not in (0x68, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x70) + tuple(range(0x35, 0x38)) + tuple(range(0x58, 0x68)): return 0xE0C000 | a
    if k < .30: return R.choice((0, 1, 2, 5, 0x10, 0x3F)) << 16 | R.randrange(0x2000, 0xC000)
    if k < .55: return R.choice((0xE0, 0xE1, 0, 1)) << 16 | R.randrange(0x400, 0xA000)            # what the video shows
    if k < .60: return R.choice((0xE0, 0xE1, 0)) << 16 | R.randrange(0xD000, 0x10000)            # language card
    if k < .65: return 0xE10000 | R.randrange(0x9D00, 0xA000)                                  # SHR scan line bytes, palettes
    if k < .70: return 0xE00000 | R.randrange(0xC100, 0xD000)                                  # slot ROMs
    if k < .74: return R.choice((0xFC, 0xFD, 0xFE, 0xFF, 0xF0)) << 16 | R.randrange(0x10000)
    if k < .78: return 0xE0C000 | R.choice((0x3C, 0x3D, 0x3E, 0x3F))                            # DOC
    if k < .83: return 0xE0C0E0 | R.randrange(16)                                              # IWM
    if k < .86: return 0xE0C0F0 | R.randrange(16)                                              # hard disk
    if k < .89: return 0xE0C400 | R.randrange(256)                                             # Phasor
    if k < .91: return 0xE0C038 | R.randrange(4)                                               # SCC
    if k < .93: return 0xE0C024 | R.randrange(4)                                               # ADB
    # any switch but C068 (memory state) and C035 to C037 (shadow, speed), which the program sets on its own
    while True:
        a = R.randrange(0x100)
        if a not in (0x68, 0x35, 0x36, 0x37) and not 0x58 <= a <= 0x5F: return 0xE0C000 | a
RDL = (0xAF, 0xBF, 0x2F, 0x0F, 0x4F, 0x6F, 0xEF, 0xCF)          # LDA AND ORA EOR ADC SBC CMP long, LDA long,X
IMM = (0xA9, 0x29, 0x09, 0x49, 0x69, 0xE9, 0xC9, 0xA2, 0xA0, 0xE0, 0xC0, 0x89)
IMP = (0xAA, 0xA8, 0x8A, 0x98, 0xE8, 0xC8, 0xCA, 0x88, 0x18, 0x38, 0xB8, 0x0A, 0x4A, 0x2A, 0x6A, 0x1A, 0x3A, 0xEB, 0x9B, 0xBB)
DPS = (0xA5, 0x85, 0x65, 0xE5, 0xC5, 0x25, 0x05, 0x45, 0xE6, 0xC6, 0x06, 0x46, 0x26, 0x66, 0xA6, 0xA4, 0x86, 0x84, 0x64, 0xB5, 0x95,
       0xB2, 0x92, 0xB1, 0x91, 0xA1, 0x81, 0xA7, 0x87, 0xB7, 0x97, 0x04, 0x14, 0x24)
ABS = (0xAD, 0x8D, 0x6D, 0xED, 0xCD, 0xBD, 0x9D, 0xB9, 0x99, 0xEE, 0xCE, 0x0E, 0x4E, 0x2E, 0x6E, 0xAE, 0xAC, 0x8E, 0x8C, 0x9C, 0x0C, 0x1C, 0x2C)
STACK = ((0x48, 0x68), (0xDA, 0xFA), (0x5A, 0x7A), (0x08, 0x68), (0x8B, 0xAB), (0x0B, 0x2B))
SUB = 0xFFF200


def block():
    k = R.random()
    if k < .20: return [0xA9, r8(), 0x8F] + lng(anywhere(True))
    if k < .32: return [0x8F] + lng(anywhere(True))
    if k < .50: return [R.choice(RDL)] + lng(anywhere(False))
    if k < .60: return [R.choice(IMM), r8()]
    if k < .68: return [R.choice(IMP)]
    if k < .78: return [R.choice(DPS), r8()]
    if k < .84: return [R.choice(ABS), r8(), R.randrange(0x20, 0xBF)]
    if k < .87: a, b = R.choice(STACK[:4]); return [a, R.choice((0xEA, 0x1A, 0xE8)), b]
    if k < .89: return [0x22] + lng(SUB)
    if k < .91: return [R.choice((0x10, 0x30, 0x50, 0x70, 0x90, 0xB0, 0xD0, 0xF0)), 2, 0xA9, r8()]                    # a branch over a load
    if k < .93: return [0xC2, 0x20, 0xA9, r8(), r8(), 0x8F] + lng(anywhere(True)) + [R.choice((0x69, 0xE9, 0x29)), r8(), r8(), 0xE2, 0x20]   # 16 bits
    if k < .945: return [0xA9, R.choice((0, 0, 1, 0xE0, 0xE1, 2)), 0x48, 0xAB]                                     # data bank
    if k < .955: return [0xC2, 0x30, 0xA2, r8(), R.randrange(0x20, 0x90), 0xA0, r8(), R.randrange(0x20, 0x90), 0xA9, R.randrange(1, 40), 0,
                         R.choice((0x54, 0x44)), R.choice((0, 1, 2, 0xE1)), R.choice((0, 1, 2, 0xE1)), 0xE2, 0x30]    # block move
    if k < .965: return [0xF8, R.choice((0x69, 0xE9)), r8(), 0xD8]                                               # decimal
    if k < .975: return [0xA9, R.choice((0x00, 0x04, 0x0C, 0x80, 0x84)), 0x8F] + lng(0xE0C068)
    if k < .980: return [0xA9, R.choice((0x00, 0x08, 0x18, 0x1E, 0x5F)), 0x8F] + lng(0xE0C035)
    if k < .984: return [0xA9, R.choice((0x80, 0x80, 0x80, 0x80 if FAST else 0x00, 0x80 if FAST else 0x9F)), 0x8F] + lng(0xE0C036)
    if k < .990: return [0xA9, R.choice((0x01, 0xC1, 0xE1, 0x81, 0x41)), 0x8F] + lng(0xE0C029)                      # NEWVIDEO
    if k < (.996 if FAST else .994): return [x for v in (0x50,) * 4 for x in [0xA9, v, 0x8F] + lng(0xE0C05A)] + [0xA9, r8() & 0xF0, 0x8F] + lng(0xE0C05D)  # ZipGS speed
    return [0xA9, 0x10 if FAST else r8(), 0x8F] + lng(0xE0C000 | (0x59 if FAST else R.randrange(0x58, 0x60)))


SEG = 0x600
for FAST in (False, True):
    rom[:] = bytes(R.randrange(256) for _ in range(0x40000))
    starts = [(b, a) for b in (0xFD, 0xFE) for a in range(0x100, 0xFA00, SEG)]
    R.shuffle(starts)
    for i, (b, a) in enumerate(starts):
        c = [0xE2, 0x30, 0xD8, 0x78]
        if FAST: c += [0xA9, 0x0C, 0x8F] + lng(0xBC0000)     # TransWarp GS: full speed, also with interrupts off
        # some segments set the disks and a direct page of their own
        if i % 5 == 0: c += [0xC2, 0x20, 0xA9, 0, R.choice((0, 0x1F, 0x40)), 0x5B, 0xE2, 0x20]
        if i % 3 == 0 and not FAST:                                     # IWM: 3.5" or 5.25", motor on, Q6/Q7, a poll of the data register
            c += [0xA9, R.choice((0x00, 0x40, 0xC0)), 0x8F] + lng(0xE0C031) + [0xAF] + lng(0xE0C0E9) + [0xAF] + lng(0xE0C0EA) + [0xAF] + lng(0xE0C0EE) + [0xAF] + lng(0xE0C0EC)
            c += ([0xAF] + lng(0xE0C0EC) + [0x8F] + lng(0x012000 + i)) * 12
            for p in range(4): c += [0xAF] + lng(0xE0C0E1 + 2 * (p + i & 3)) + [0xAF] + lng(0xE0C0E0 + 2 * (p + i & 3))
        if i % 4 == 1 and not FAST:                                     # one block of the hard disk by its registers: unit, block, read or write
            for reg, v in ((3, R.choice((0x70, 0xF0))), (4, 0), (5, 0x20), (6, r8()), (7, 0), (2, R.choice((1, 1, 2)))): c += [0xA9, v, 0x8F] + lng(0xE0C0F0 + reg)
            c += [0xAF] + lng(0xE0C0F0) + [0xAF] + lng(0xE0C0F1)
        while len(c) < SEG - 48: c += block()
        nb, na = starts[(i + 1) % len(starts)]
        c += [0xE2, 0x30, 0x5C] + lng(nb << 16 | na)
        assert len(c) <= SEG
        put(b, a, c)
    b, a = starts[0]
    start = ([0x78, 0x18, 0xFB, 0xC2, 0x30, 0xA2, 0xFF, 0x01, 0x9A, 0xA9, 0, 0, 0x5B, 0xE2, 0x30, 0xA9, 0, 0x48, 0xAB,
         0xA9, 0x80, 0x8F] + lng(0xE0C036) + [0xA9, 0x08, 0x8F] + lng(0xE0C035) + [0x5C] + lng(b << 16 | a))
    put(0xFF, 0xF000, start)
    put(0xFF, 0xF1F0, [0x40]); put(0xFF, SUB & 0xFFFF, [0x1A, 0x49, 0x5A, 0xE8, 0x6B])
    for v in range(0xFFE4, 0x10000, 2): put(0xFF, v, [0xF0, 0xF1])
    put(0xFF, 0xFFFC, [0x00, 0xF0])
    open('%s/rom%s.hex' % (O, 'f' if FAST else ''), 'w').write('\n'.join('%02x' % x for x in rom))
tw = bytearray(R.randrange(256) for _ in range(0x8000))
tw[0x7800:0x7800 + len(start)] = bytes(start[:-4] + [0x5C] + lng(0xBCF180))     # an instruction in bank $BC ends the card's start
tw[0x7180:0x7184] = bytes(start[-4:]); tw[0x71F0] = 0x40
for v in range(0x7FE4, 0x8000, 2): tw[v:v + 2] = bytes([0xF0, 0xF1])
tw[0x7FFC:0x7FFE] = bytes([0x00, 0xF8])      # bank 0's $F800 to $FFFF are the card's until then
open(O + '/twgs_rom.hex', 'w').write('\n'.join('%02x' % x for x in tw))


def woz(p, disk_type, sides, tracks, blocks, bits):
    d = bytearray(1536)
    d[0:12] = b'WOZ2\xff\n\r\n\0\0\0\0'
    d[12:20] = b'INFO' + (60).to_bytes(4, 'little')
    d[20:20 + 60] = bytes([2, disk_type, 0, 0, 0]) + b'bench'.ljust(32) + bytes([sides, 1, 32 if disk_type == 1 else 16, 0, 0, 0, 0, blocks, 0]) + bytes(14)
    d[80:88] = b'TMAP' + (160).to_bytes(4, 'little')
    d[88:248] = bytes([255]) * 160
    for i in range(tracks):
        if disk_type == 1:
            for q in (-1, 0, 1):
                if i * 4 + q >= 0: d[88 + i * 4 + q] = i
        else: d[88 + i] = i
    d[248:256] = b'TRKS' + (1280 + tracks * blocks * 512).to_bytes(4, 'little')
    for i in range(tracks):
        d[256 + 8 * i:264 + 8 * i] = (3 + i * blocks).to_bytes(2, 'little') + blocks.to_bytes(2, 'little') + bits.to_bytes(4, 'little')
        d += bytes(R.randrange(0x96, 0x100) for _ in range(blocks * 512))
    open(p, 'w').write('\n'.join('%02x' % x for x in d))
    return len(d)


print(woz(O + '/d525.hex', 1, 1, 8, 13, 51200), woz(O + '/d35.hex', 2, 2, 8, 19, 74000))
