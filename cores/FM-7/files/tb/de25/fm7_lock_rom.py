#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""ROMs of our own for tb/de25/fm7_lock.sh: random 6809 programs for both CPUs, as the core's $readmemh files, and a disk.
usage: fm7_lock_rom.py DIR SEED [keep]
Straight-line blocks that load, store and compute at random and use every device: interrupt masks, sound, palettes, planes, sub CPU
halt, tape, kanji, disk, and on the FM77AV the MMR, the window, both screen modes, the drawing unit and the sub monitors. The
stacks, vectors and program pages are never remapped. The tape bit and the blanking bits are read and dropped, for the reason
in de25/NOTES.md, "One known difference"; with `keep` they go to RAM (for the runs that take those modules from the port)."""
import os
import random
import struct
import sys

out, seed, keep = sys.argv[1], int(sys.argv[2]), 'keep' in sys.argv[3:]


def w(a):
    return (a >> 8) & 255, a & 255


class Asm:
    def __init__(self, r, org, size, end):
        self.r, self.org, self.end, self.pc = r, org, end, org
        self.rom = bytearray(r.randrange(256) for _ in range(size))

    def emit(self, *b):
        for x in b:
            self.rom[self.pc - self.org] = x & 255
            self.pc += 1

    def lda(self, v): self.emit(0x86, v)
    def sta(self, a): self.emit(0xB7, *w(a))
    def poke(self, a, v): self.lda(v); self.sta(a)
    def peek(self, a, to=None): self.emit(0xB6, *w(a)); self.sta(to if to is not None else self.ram())

    def drop(self, a):              # a bit that the two texts may see 21 ns apart
        if keep: self.peek(a)
        else: self.emit(0x34, 0x01, 0x1A, 0x50, 0xB6, *w(a)); self.lda(self.r.randrange(256)); self.emit(0x35, 0x01)

    def loop(self, n, body):        # n times, B counts
        self.emit(0xC6, n); a = self.pc; body(); self.emit(0x5A, 0x26, (a - (self.pc + 3)) & 255)

    def wait(self, reg, bit, clear, turns):     # until the bit is clear (or set), but not for ever
        self.emit(0x10, 0x8E, *w(turns)); a = self.pc
        self.emit(0x31, 0x3F, 0x27, 7, 0xB6, *w(reg), 0x85, bit, 0x26 if clear else 0x27)
        self.emit(a - (self.pc + 1))

    def alu(self):
        r, e, k = self.r, self.emit, self.r.randrange(16)
        if k == 0: self.lda(r.randrange(256)); e(0xC6, r.randrange(256))
        elif k == 1: e(0xCC, r.randrange(256), r.randrange(256))
        elif k == 2: e(r.choice((0x8B, 0x88, 0x84, 0x8A, 0x80, 0x89, 0x82, 0x81)), r.randrange(256))
        elif k == 3: e(r.choice((0xCB, 0xC8, 0xC4, 0xCA, 0xC0, 0xC9, 0xC2, 0xC1)), r.randrange(256))
        elif k == 4: e(r.choice((0x49, 0x59, 0x46, 0x56, 0x48, 0x58, 0x47, 0x57, 0x43, 0x53, 0x40, 0x50, 0x4C, 0x5A, 0x4D)))
        elif k == 5: e(0x3D)
        elif k == 6: e(r.choice((0x19, 0x1D, 0x12)))
        elif k == 7: e(r.choice((0x1E, 0x1F)), r.choice((0x89, 0x98, 0x12, 0x21, 0x01, 0x10, 0x03)))
        elif k in (8, 9): e(r.choice((0xB7, 0xF7, 0xFD, 0xBF, 0xFF)), *w(self.ram()))
        elif k in (10, 11): e(r.choice((0xB6, 0xF6, 0xFC, 0xBE, 0xFE, 0xBB, 0xF3, 0xB8, 0xB1)), *w(self.ram()))
        elif k == 12: e(r.choice((0x7C, 0x7A, 0x73, 0x70, 0x7F, 0x78, 0x74, 0x79, 0x76, 0x7D)), *w(self.ram()))
        elif k == 13: e(0x8E, *w(self.ram()), 0xA6, 0x80, 0xE7, 0x80, 0xEC, r.randrange(16), 0xED, 0x81)
        elif k == 14:
            e(0x34, 0x16); e(*r.choice(((0x35, 0x16), (0x35, 0x16), (0x35, 0x14, 0x32, 0x61))))    # the last leaves a byte: LEAS 1,S
        else: e(r.choice((0x26, 0x27, 0x25, 0x2A, 0x2D, 0x2E, 0x22)), 3, 0x7C, *w(self.ram()))


# ---- the main CPU: the program in the BASIC ROM's place, $8000-$FBFF; stack and a routine in $FC00-$FC7F
def main_cpu(av, r):
    m = Asm(r, 0x8000, 31744, 0xF700)
    m.ram = lambda: r.randrange(0x0100, 0x7FF0 if av else 0x7B00)
    e, poke = m.emit, m.poke
    e(0x7E, 0, 0)
    firq = m.pc; e(0x34, 0x02, 0xB6, *w(0xFD04), 0x7C, *w(0xFC20), 0x35, 0x02, 0x3B)
    irq = m.pc
    e(0xB6, *w(0xFD03), 0xB6, *w(0xFD01), 0x7C, *w(0xFC21))
    if av:                                      # the YM2203's timers: flags off
        for a, v in ((0xFD16, 0x27), (0xFD15, 3), (0xFD15, 0), (0xFD16, 0x3F), (0xFD15, 2), (0xFD15, 0)): poke(a, v)
    e(0x3B)
    other = m.pc; e(0x7C, *w(0xFC22), 0x3B)
    m.rom[1:3] = bytes(w(m.pc)); start = m.pc
    vec = {0xFFF2: other, 0xFFF4: other, 0xFFF6: firq, 0xFFF8: irq, 0xFFFA: other, 0xFFFC: other}
    e(0x1A, 0x50, 0x10, 0xCE, *w(0xFC7C))
    if av: poke(0xFD10, 2)                      # the initiator ROM off
    for a, v in vec.items(): e(0xCC, *w(v), 0xFD, *w(a))
    # LDA $xxxx from the RAM under the ROM: STA $FD0F, STB $9000, LDB $9000, LDA $FD0F, RTS
    for i, b in enumerate((0xB7, 0xFD, 0x0F, 0xF7, 0x90, 0x00, 0xF6, 0x90, 0x00, 0xB6, 0xFD, 0x0F, 0x39)): poke(0xFC00 + i, b)
    if av:
        for s in range(4):
            poke(0xFD90, s)
            for p in range(16): poke(0xFD80 + p, 0x30 + p if p > 7 else r.choice((0x30 + p, r.randrange(16), 0x20 + r.randrange(16))))
    poke(0xFD37, 0); poke(0xFD02, 5); poke(0xFD1D, 0x80)
    e(0x1C, 0xAF)
    top = m.pc
    st = {'motor': 0, 'mmr': 0}

    def halt(body):
        poke(0xFD05, 0x80); m.wait(0xFD05, 0x80, False, 200); body(); poke(0xFD05, r.choice((0, 0, 0x40))); poke(0xFD05, 0)

    def shared():
        for _ in range(r.randrange(2, 12)): m.lda(r.randrange(256)); m.sta(0xFC80 + r.randrange(128)); m.peek(0xFC80 + r.randrange(128))

    def aperture():                             # video RAM, sub RAM and the drawing unit through the MMR
        seg = r.randrange(4); poke(0xFD90, seg); poke(0xFD84, 0x10 + r.randrange(12)); poke(0xFD85, r.choice((0x1D, 0x1C, 0x1D)))
        poke(0xFD93, 0x80)
        for _ in range(r.randrange(2, 10)): m.lda(r.randrange(256)); m.sta(r.randrange(0x4000, 0x5000)); m.peek(r.randrange(0x4000, 0x5000))
        poke(0x5411 + r.randrange(2), r.randrange(256)); poke(0x5410, 0x80 | r.randrange(8))
        for _ in range(4): m.peek(r.randrange(0x4000, 0x5000))
        poke(0x5410, 0); poke(0x5430, r.choice((0, 0x20, 0x40, 0x60)))
        poke(0xFD84, r.randrange(16)); poke(0xFD85, 0x20 + r.randrange(16)); poke(0xFD93, st['mmr'])

    def ym(a, v, base):
        d, c = (0xFD0E, 0xFD0D) if not base else (0xFD16, 0xFD15)
        for x, y in ((d, a), (c, 3), (c, 0), (d, v), (c, 2), (c, 0)): poke(x, y)

    def sound():
        ym(7, r.randrange(256) & 0x3F, 0)
        for _ in range(4): ym(r.randrange(14), r.randrange(256), 0)
        if av:
            c = r.randrange(3)                  # a voice that is heard, then a random register or two
            for op in range(0, 16, 4): ym(0x50 + op + c, 0x1F, 1); ym(0x40 + op + c, r.randrange(48), 1); ym(0x30 + op + c, r.randrange(128), 1)
            ym(0xB0 + c, r.randrange(64), 1); ym(0xA4 + c, r.randrange(8, 64), 1); ym(0xA0 + c, r.randrange(256), 1); ym(0x28, 0xF0 + c, 1)
            for _ in range(2): ym(r.randrange(0x30, 0xB4), r.randrange(256), 1)
            ym(0x26, r.randrange(256), 1); ym(0x27, 0x0F, 1)
            poke(0xFD15, 4); m.peek(0xFD16); poke(0xFD15, 0)

    def disk(write):
        poke(0xFD1D, 0x80); poke(0xFD1C, r.randrange(2)); poke(0xFD1B, r.randrange(8)); poke(0xFD18, 0x1E)
        m.wait(0xFD1F, 0x40, False, 3000); m.peek(0xFD18)
        poke(0xFD1A, r.randrange(1, 17)); e(0x8E, *w(r.randrange(0x0400, 0x3000)), 0x5F)
        poke(0xFD18, 0xA0 if write else 0x80)
        e(0x10, 0x8E, *w(40000)); a = m.pc
        # LEAY -1,Y / BEQ out / LDA $FD1F / BMI byte / BITA #$40 / BEQ a / BRA out / byte: ... BRA a
        e(0x31, 0x3F, 0x27, 0, 0xB6, 0xFD, 0x1F, 0x2B, 6, 0x85, 0x40, 0x27); e(a - (m.pc + 1)); e(0x20, 7)
        if write: e(0xA6, 0x80, 0xB7, 0xFD, 0x1B)
        else: e(0xB6, 0xFD, 0x1B, 0xA7, 0x80)
        e(0x20); e(a - (m.pc + 1)); m.rom[a + 3 - m.org] = (m.pc - (a + 4)) & 255
        m.peek(0xFD18); m.peek(0xFD19); m.peek(0xFD1A)
        if r.randrange(3) == 0: poke(0xFD18, 0xD0)

    def io(n):
        k = r.randrange(24 if av else 15)
        if k == 0: poke(0xFD02, r.randrange(8) | r.randrange(2))
        elif k == 1: m.peek(r.choice((0xFD00, 0xFD01, 0xFD03, 0xFD04, 0xFD05, 0xFD0E, 0xFD37, 0xFD38, 0xFD1F, 0xFD06)))
        elif k == 2: m.drop(0xFD02)
        elif k == 3: poke(0xFD00, (r.randrange(256) & 0xFD) | st['motor']); poke(0xFD01, r.randrange(256))
        elif k in (4, 5): poke(0xFD38 + r.randrange(8), r.randrange(256))
        elif k == 6: poke(0xFD37, r.choice((0, 0, 0, r.randrange(256))))
        elif k == 7: sound()
        elif k in (8, 9): halt(shared)
        elif k == 10 and not st['motor']: e(0xCC, *w(r.randrange(65536)), 0xFD, *w(0xFD20), *([0x12] * 30)); m.peek(0xFD22); m.peek(0xFD23)
        elif k == 11: m.loop(r.randrange(20, 200), lambda: m.sta(0xFD03))
        elif k == 12: e(0x1C, 0xAF)
        elif k == 13: e(0x34, 0x01, 0x1A, 0x50, 0xBD, *w(0xFC00), 0x35, 0x01)
        elif k == 14: poke(0xFD05, 0x40); poke(0xFD05, 0)
        elif k == 15: poke(0xFD12, r.choice((0, 0x40)))
        elif k == 16: m.drop(0xFD12)
        elif k in (17, 18):
            for _ in range(3):
                for i, v in enumerate((r.randrange(16), r.randrange(256), r.randrange(16), r.randrange(16), r.randrange(16))): poke(0xFD30 + i, v)
        elif k == 19: st['mmr'] = r.choice((0, 0x40, 0x80, 0x80, 0xC0)); poke(0xFD92, r.randrange(256)); poke(0xFD93, st['mmr'])
        elif k == 20: poke(0xFD90, r.randrange(4)); m.peek(0xFD80 + r.randrange(16))
        elif k == 21 and n % 5 == 0: poke(0xFD13, r.randrange(3))
        else:
            if av: halt(aperture)

    n = 0
    while m.pc < m.end:
        n += 1
        if n % 97 == 0: disk(r.randrange(3) == 0)
        elif n % 151 == 0:
            st['motor'] ^= 2
            if av and st['motor']: st['mmr'] = 0; poke(0xFD93, 0)      # with the MMR on there is no tape turbo
            poke(0xFD00, 0x40 | st['motor'])
            if not st['motor']: m.loop(60, lambda: e(0x12, 0x12))   # the tape's last request ends before a kanji read
        elif r.randrange(5) == 0: io(n)
        else: m.alu()
    e(0x7E, *w(top))
    return m.rom, vec, start


# ---- the sub CPU: $E000-$FFFF; stack at $CFF0
def sub_cpu(av, r):
    s = Asm(r, 0xE000, 8192, 0xFC00)
    s.ram = lambda: r.choice((r.randrange(0xC000, 0xCF00), r.randrange(0xC000, 0xCF00), r.randrange(0xD380, 0xD400)))
    e, poke = s.emit, s.poke
    firq = s.pc; e(0x34, 0x02, 0xB6, *w(0xD400), 0xB6, *w(0xD401), 0x7C, *w(0xCFF1), 0x35, 0x02, 0x3B)
    irq = s.pc; e(0xB6, *w(0xD402), 0x7C, *w(0xCFF2), 0x3B)
    nmi = s.pc; e(0x7C, *w(0xCFF3), 0x3B)
    start = s.pc
    e(0x1A, 0x50, 0x10, 0xCE, *w(0xCFF0), 0xB6, *w(0xD408), 0xB6, *w(0xD40A), 0x1C, 0xAF)
    top = s.pc

    def fill():
        e(0x8E, *w(r.randrange(0xBE00)), 0xCC, r.randrange(256), r.randrange(256))
        e(0x10, 0x8E, *w(r.randrange(8, 120))); a = s.pc
        e(0xED, 0x81, 0x31, 0x3F, 0x26); e(a - (s.pc + 1))

    def io():
        k = r.randrange(22 if av else 14)
        if k < 4: fill()
        elif k == 4: e(0xB6, *w(0xD409)); fill(); s.sta(0xD409)
        elif k == 5: (s.sta if r.randrange(6) == 0 else s.peek)(0xD408)
        elif k == 6: (s.sta if r.randrange(2) else s.peek)(0xD40A)
        elif k == 7: (s.sta if r.randrange(2) else s.peek)(0xD40D)
        elif k == 8: poke(0xD40E, r.randrange(64)); poke(0xD40F, r.randrange(256))
        elif k == 9: s.loop(r.randrange(20, 200), lambda: e(0xB6, *w(0xD403)))
        elif k == 10: s.peek(0xD404)
        elif k == 11: s.peek(0xD400); s.peek(0xD401)
        elif k == 12: s.peek(0xD800 + r.randrange(0x800))
        elif k == 13: s.peek(r.randrange(0xC000)); s.emit(0x7C, *w(r.randrange(0xC000)))
        elif k in (14, 15):                     # the drawing unit: a command, then reads that draw
            poke(0xD411, r.randrange(8)); poke(0xD412, r.randrange(256)); poke(0xD41B, r.randrange(8))
            for i in range(3): poke(0xD41C + i, r.randrange(256))
            poke(0xD413 + r.randrange(8), r.randrange(256)); poke(0xD410, 0x80 | r.randrange(8))
            for _ in range(8): s.peek(r.randrange(0x4000))
            poke(0xD410, 0)
        elif k in (16, 17):                     # a line
            poke(0xD410, 0x80); poke(0xD411, r.randrange(8)); poke(0xD412, 0); poke(0xD41B, 0)
            poke(0xD422, r.randrange(256)); poke(0xD423, r.randrange(256))
            for i, v in enumerate((*w(r.randrange(640)), *w(r.randrange(200)), *w(r.randrange(640)), *w(r.randrange(200)))): poke(0xD424 + i, v)
            for _ in range(6): s.alu()
            poke(0xD410, 0)
        elif k == 18: poke(0xD430, r.choice((0, 0, 0x20, 0x40, 0x60, 4, 1, 0x80)))
        elif k in (19, 20): s.drop(0xD430)
        else: poke(0xD430, 0); poke(0xD431, r.randrange(256)); s.peek(0xD432)

    while s.pc < s.end:
        (io if r.randrange(5) == 0 else s.alu)()
    e(0x7E, *w(top))
    for a, v in ((0xFFF2, irq), (0xFFF4, irq), (0xFFF6, firq), (0xFFF8, irq), (0xFFFA, irq), (0xFFFC, nmi), (0xFFFE, start)):
        s.rom[a - 0xE000:a - 0xE000 + 2] = bytes(w(v))
    return s.rom


def rnd(n, k):
    r = random.Random('%d/%s' % (seed, k))
    return bytearray(r.randrange(256) for _ in range(n))


def save(name, data):
    with open(os.path.join(out, name), 'w') as f:
        f.write('\n'.join('%02X' % b for b in data) + '\n')


os.makedirs(out, exist_ok=True)
rom, vec, start = main_cpu(False, random.Random(seed * 10))
save('fbasic300.rom.mem', rom)
boot = rnd(2048, 'boot')
for bank in range(4):
    for a, v in list(vec.items()) + [(0xFFFE, start)]:
        boot[bank * 512 + a - 0xFE00:bank * 512 + a - 0xFE00 + 2] = bytes(w(v))
save('TL11_11_M152.rom.mem', boot)
rom, vec, start = main_cpu(True, random.Random(seed * 10 + 1))
save('fm77av_fbasic30.rom.mem', rom)
init = rnd(8192, 'init'); init[0x1FFE:] = bytes(w(start)); save('fm77av_initiate.rom.mem', init)
for i, n in enumerate(('subsys_m154', 'fm77av_subsys_a', 'fm77av_subsys_b')): save(n + '.rom.mem', sub_cpu(i > 0, random.Random(seed * 10 + 2 + i)))
save('subsys_m153.rom.mem', rnd(2048, 'm153'))
save('fm77av_subsyscg.rom.mem', rnd(8192, 'cg'))
save('fm77av_boot_basic.rom.mem', rnd(480, 'bb')); save('fm77av_boot_dos.rom.mem', rnd(480, 'bd'))

# a .d77 of 8 tracks, 2 sides, 16 sectors of 256 bytes
img, body, table = random.Random(seed * 10 + 9), bytearray(), [0] * 164
for t in range(16):
    table[t] = 0x2B0 + len(body)
    for s in range(1, 17):
        body += struct.pack('<BBBBHBBB5xH', t >> 1, t & 1, s, 1, 16, 0, 0, 0, 256) + bytes(img.randrange(256) for _ in range(256))
head = b'LOCK'.ljust(17, b'\0') + bytes(9) + b'\0' + b'\0' + struct.pack('<I', 0x2B0 + len(body)) + struct.pack('<164I', *table)
open(os.path.join(out, 'disk.d77'), 'wb').write(head + body)
