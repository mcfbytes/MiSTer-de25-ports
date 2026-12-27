#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A machine for msx_lock.sh without a line of a real BIOS: page 0 is a random Z80 program (no jump out of it, all accesses to RAM,
# to the cartridge windows and to the ports of the machine's devices), the cartridges and the disk are random bytes.
# usage: msx_lock_pack.py KIND SEED DIR     KIND: turbor | z80 | tms    writes DIR/xml/m.xml, DIR/m*.bin, DIR/d.dsk
import os, random, sys
kind, seed, D = sys.argv[1], int(sys.argv[2]), sys.argv[3]
R = random.Random(kind + str(seed)); r8 = lambda: R.randrange(256); pick = R.choice
os.makedirs(D + '/xml', exist_ok=True)
code = bytearray()
def ld(a): return bytes([0x3E, a])
def out(p, v): return ld(v) + bytes([0xD3, p])
def w16(n): return bytes([n & 255, n >> 8])
def ram(): return R.randrange(0xC000, 0xEE00)
def slots(p1=None, p2=None):                        # A8h: page 0 = slot 0, page 3 = slot 3
    p1 = R.randrange(4) if p1 is None else p1; p2 = R.randrange(4) if p2 is None else p2
    return out(0xA8, 0xC0 | p2 << 4 | p1 << 2)
def sub(p1, p2): return ld(p2 << 4 | p1 << 2) + b'\x32\xff\xff'
def reg(n, v): return b'\xf3' + out(0x99, v) + out(0x99, 0x80 | n) + b'\xfb'
def win():                                          # an address in pages 1 and 2, not the disk controllers' registers
    a = R.randrange(0x4000, 0xC000)
    return a if a & 0x3FFF < 0x3FF0 else a - 0x20
def safe(): return b'' if kind == 'tms' else sub(pick((0, 1)), pick((0, 1)))
MODES = ((0, 0x10), (0, 0), (2, 0), (4, 0), (6, 0), (8, 0), (10, 0), (14, 0), (4, 0x10), (0, 8))
def vdp():
    k = R.randrange(10)
    if kind == 'tms':
        if k < 3:
            m = pick(((0, 0x10), (0, 0), (2, 0), (0, 8))); return reg(0, m[0]) + reg(1, 0xE0 | m[1] | R.randrange(4))
        if k < 6: return reg(R.randrange(2, 8), r8())
    else:
        if k == 0:
            m = pick(MODES); return reg(0, m[0] | pick((0, 16))) + reg(1, 0x60 | m[1] | R.randrange(4))
        if k == 1: return reg(R.randrange(2, 8), r8())
        if k == 2: return reg(pick((8, 9)), r8() & 0xBE)
        if k == 3: return reg(R.randrange(10, 28), r8())
        if k == 4: return reg(16, R.randrange(16)) + out(0x9A, r8() & 0x77) + out(0x9A, r8() & 7)
        if k == 5:                                  # a command: R32 to R46 through R17 and port 9Bh
            s = reg(17, 32)
            p = [r8(), pick((0, 1)), r8(), R.randrange(4), r8(), pick((0, 1)), r8(), R.randrange(4),
                 r8(), 0, R.randrange(1, 40), 0, r8(), r8() & 0x7F, pick((0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0)) | R.randrange(16)]
            return s + b''.join(out(0x9B, x) for x in p)
        if k == 6: return b'\xf3' + reg(15, R.randrange(10))[1:-1] + b'\xdb\x99\x32' + w16(ram()) + out(0x99, 0) + out(0x99, 0x8F) + b'\xfb'
    a = R.randrange(0x4000)
    s = b'\xf3' + out(0x99, a & 255) + out(0x99, a >> 8 | pick((0x40, 0x40, 0))) + b'\xfb'
    if s[6] & 0x40: return s + b'\x21' + w16(ram() & 0xFF00) + b'\x01\x98' + bytes([R.randrange(4, 60)]) + b'\xed\xb3'       # OTIR
    return s + b'\x21' + w16(ram() & 0xFF00) + b'\x01\x98' + bytes([R.randrange(4, 60)]) + b'\xed\xb2'                       # INIR
def port():
    P = {'turbor': 'psg psg opll opll rtc time cpu pcm map ppi key s1985 rst scc midi',
         'z80': 'psg psg opll opll rtc map ppi key s1985 rst scc scc', 'tms': 'psg psg psg ppi key opm opm scc'}[kind].split()
    k = pick(P)
    if k == 'psg':
        n = R.randrange(14); return out(0xA0, n) + out(0xA1, r8() & (0x3F if n == 7 else 255) | (0x80 if n == 7 else 0)) + b'\xdb\xa2\x32' + w16(ram())
    if k == 'opll':
        n = pick((*range(8), 0x0E, *range(0x10, 0x19), *range(0x20, 0x29), *range(0x30, 0x39))); return out(0x7C, n) + b'\x06\x04\x10\xfe' + out(0x7D, r8()) + b'\x06\x08\x10\xfe'
    if k == 'rtc': return out(0xB4, R.randrange(13)) + out(0xB5, r8()) + b'\xdb\xb5\x32' + w16(ram())
    if k == 'time': return pick((out(0xE6, 0), b'\xdb\xe6\x32' + w16(ram()) + b'\xdb\xe7\x32' + w16(ram())))
    if k == 'cpu': return out(0xE4, 6) + out(0xE5, pick((0x60, 0x40, 0x40))) + b'\x00\x00'
    if k == 'pcm': return pick((out(0xA5, R.randrange(4)), out(0xA4, r8()), b'\xdb\xa4\x32' + w16(ram())))
    if k == 'map': return out(pick((0xFD, 0xFE)), r8())
    if k == 'ppi': return out(pick((0xAA, 0xAA, 0xAB)), r8() & 0x7F)
    if k == 'key': return b'\xdb\xa9\x32' + w16(ram())
    if k == 's1985': return out(0x40, 0xFE) + out(pick(range(0x41, 0x50)), r8()) + b'\xdb' + bytes([pick(range(0x40, 0x50))]) + b'\x32' + w16(ram())
    if k == 'rst': return pick((out(0xF4, r8()), b'\xdb\xf4\x32' + w16(ram())))
    if k == 'midi': return out(pick((0xE8, 0xE9)), r8())
    if k == 'opm':                                  # SFG in slot 1: 3FF0h, 3FF1h seen at 7FF0h
        return slots(2) + ld(pick((8, *range(0x20, 0x100)))) + b'\x32\xf0\x7f' + b'\x06\x06\x10\xfe' + ld(r8()) + b'\x32\xf1\x7f' + b'\x06\x10\x10\xfe'
    return slots(1) + ld(0x3F) + b'\x32\x00\x90' + slots(1, 1) + b'\x3e\x3f\x32\x00\x90' + b''.join(ld(r8()) + b'\x32' + w16(0x9800 + pick((R.randrange(128), R.randrange(128, 144)))) for _ in range(6))
def disk():                                         # commands of the controllers with their data, bounded loops
    if kind == 'turbor':                            # TC8566AF at 7FF8h: motor, then seek and read
        w = lambda a, v: ld(v) + b'\x32' + w16(a)
        s = sub(2, 0) + slots(3) + w(0x7FFA, 0x1C)
        for c in ([0x0F, 0, 0], [0x08], [0x06, 0, 0, 0, R.randrange(1, 9), 2, 9, 0x50, 0xFF]):
            s += b''.join(ld(x) + b'\x32\xfb\x7f\x06\x14\x10\xfe' for x in c)
        return s + b'\x11\x00\xd0\x06\x00' + b'\x3a\xfb\x7f\x12\x13\x10\xf9' * 2 + safe()
    s = (sub(2, 0) if kind == 'z80' else b'') + slots(3)      # WD2793, registers 7FF8h to 7FFDh
    w = lambda a, v: ld(v) + b'\x32' + w16(a)
    s += w(0x7FFD, 0x80) + w(0x7FFC, R.randrange(2)) + w(0x7FFA, R.randrange(1, 10)) + w(0x7FF8, pick((0x00, 0x80, 0x80, 0x80, 0x10, 0xC0)))
    return s + b'\x11\x00\xd0\x06\x00' + b'\x3a\xfb\x7f\x12\x13\x3a\xf8\x7f\x12\x10\xf5' * 3 + safe()
def alu():
    k = R.randrange(12)
    hl = b'\x21' + w16(pick((ram(), ram(), win())))
    reg8 = lambda: pick((0, 1, 2, 3, 4, 5, 7))
    if k < 3: return bytes([0x80 | R.randrange(8) << 3 | reg8() for _ in range(R.randrange(1, 6))])
    if k == 3: return hl + bytes([pick((0x40 | reg8() << 3 | 6, 0x70 | reg8(), 0x34, 0x35, 0x80 | R.randrange(8) << 3 | 6)) for _ in range(1)])
    if k == 4: return bytes([0xCB, r8() & 0xF8 | reg8()]) + hl + bytes([0xCB, r8() & 0xF8 | 6])
    if k == 5: return bytes([pick((0xDD, 0xFD)), 0x21]) + w16(ram()) + bytes([pick((0xDD, 0xFD)), 0x21]) + w16(ram())
    if k == 6:                                      # (IX+d): IX set again just before
        p = pick((0xDD, 0xFD)); q = pick((0x34, 0x35, 0x46, 0x70, 0x86, 0xBE, 0xCB))
        return bytes([p, 0x21]) + w16(ram()) + bytes([p, q, r8() & 127]) + (bytes([r8() & 0xF8 | 6]) if q == 0xCB else b'')
    if k == 7: return b'\x21' + w16(pick((win(), ram()))) + b'\x11' + w16(ram()) + b'\x01' + bytes([R.randrange(1, 60), 0]) + bytes([0xED, pick((0xB0, 0xA0, 0xB1, 0xA1))])
    if k == 8: return bytes([0xED, pick((0x44, 0x42, 0x4A, 0x52, 0x5A, 0x62, 0x6A, 0x57, 0x5F))]) + hl + bytes([0xED, pick((0x67, 0x6F))])
    if k == 9: return bytes([pick((0x27, 0x2F, 0x37, 0x3F, 0x07, 0x0F, 0x17, 0x1F, 0x08, 0xD9, 0xEB, 0x09, 0x19, 0x29, 0x03, 0x13, 0x0B, 0x1B)) for _ in range(5)])
    if k == 10:
        a, b = R.sample((0xC5, 0xD5, 0xE5, 0xF5), 2); return bytes([a, b]) + bytes([0x80 | R.randrange(8) << 3 | reg8()]) + bytes([a - 4, b - 4])
    b = bytes([0x80 | R.randrange(8) << 3 | reg8() for _ in range(R.randrange(1, 9))])
    return bytes([pick((0x20, 0x28, 0x30, 0x38, 0x18)), len(b)]) + b
def mem():
    s = safe() + slots()
    for _ in range(R.randrange(2, 7)):
        a = win(); s += pick((b'\x3a' + w16(a) + b'\x32' + w16(ram()), ld(r8()) + b'\x32' + w16(a), b'\x2a' + w16(a) + b'\x22' + w16(ram())))
    return s
def mul(): return b'\x21' + w16(r8() * 257) + b'\x01' + w16(R.randrange(65536)) + pick((b'\xed\xc3', b'\xed\xf3', b'\xed\xc1', b'\xed\xc9')) + b'\x22' + w16(ram()) + b'\xed\x53' + w16(ram())
# ---- the start, the interrupt, the endless program ----
rom = bytearray(b'\xff' * 16384)
rom[0:3] = b'\xc3\x00\x01'
h = b'\xf5' + (b'' if kind == 'tms' else out(0x99, 1) + out(0x99, 0x8F) + b'\xdb\x99' + out(0x99, 0) + out(0x99, 0x8F)) + b'\xdb\x99\x3a\x00\xef\x3c\x32\x00\xef\xf1\xfb\xc9'
rom[0x38:0x38 + len(h)] = h
code += b'\xf3\xed\x56' + ld(0x82) + b'\xd3\xab' + out(0xA8, 0xC0) + (b'' if kind == 'tms' else ld(0) + b'\x32\xff\xff' + out(0xFF, 0) + out(0xFC, 3) + out(0xFD, 2) + out(0xFE, 1))
code += b'\x31\x00\xf8\x21\x00\xc0\x11\x01\xc0\x01\xff\x2e\x36\x00\xed\xb0\xfb'
# before the random part: the display on, a tone and one floppy command, so every run has a picture, sound and a disk access
code += reg(7, 0xF4) + reg(1, 0xE0) + b''.join(out(0xA0, n) + out(0xA1, v) for n, v in ((0, 90), (1, 0), (8, 15), (7, 0xBE))) + disk()
top = len(code)
while len(code) < 15600:
    x = R.random()
    code += alu() if x < .55 else vdp() if x < .70 else port() if x < .85 else mem() if x < .97 else mul() if kind == 'turbor' and x < .98 else disk() if x > .985 else alu()
code += b'\xc3' + w16(0x100 + top)
assert len(code) < 16384 - 0x100
rom[0x100:0x100 + len(code)] = code
def put(n, b): open('%s/%s' % (D, n), 'wb').write(b); return '<memory exactFilename="%s/%s">ROM</memory>' % (D, n)
rnd = lambda n: bytes(R.getrandbits(8) for _ in range(n))
bios, m1, m2, m3 = put('m0.bin', bytes(rom)), put('m1.bin', rnd(131072)), put('m2.bin', rnd(65536)), put('m3.bin', rnd(16384))
open(D + '/d.dsk', 'wb').write(rnd(737280))
dev = {'turbor': '''<engine>T9769</engine><device mask="0xFC" port="0x98" VDP_ID="V9958">V99xx</device><device mask="0xFC" port="0xA0" system="true">PSG</device>
 <device mask="0xFE" port="0x7C">OPLL</device><device mask="0xFE" port="0xE4">S1990</device><device mask="0xFE" port="0xE6">SYSTIMER</device><device mask="0xFE" port="0xA4">TURBOR_PCM</device>
 <device mask="0xF8" port="0xE8">MSX_MIDI</device>''',
 'z80': '''<device mask="0xFC" port="0x98" VDP_ID="V9938">V99xx</device><device mask="0xF8" port="0xA0" system="true">PSG</device><device mask="0xFE" port="0x7C">OPLL</device>''',
 'tms': '''<device mask="0xFE" port="0x98" MODE="PAL">TMS99xx</device><device mask="0xF8" port="0xA0" system="true">PSG</device>'''}[kind]
if kind != 'tms': dev += '<device mask="0xFE" port="0xB4">RTC</device><device mask="0xFF" port="0xF4">RESET_STATUS</device><device mask="0xF0" port="0x40">S1985</device>'
fdc = '<device ioRegs="7FF8" fdd_count="1">TC8566AF</device>' if kind == 'turbor' else '<device style="Philips" fdd_count="1">WD2793</device>'
blk = lambda s, c, x: '<block start="%d" count="%d">%s</block>' % (s, c, x)
sec = lambda n, x: '<secondary slot="%d">%s</secondary>' % (n, x)
x = '<msxConfig><cpu>Z80</cpu><wait_count>1</wait_count><cpu_frequency>0</cpu_frequency>%s<device mask="0xF8" port="0xA8">PPI</device>' % dev
# a ROM comes last: the loader (both texts) drops a last record without data behind it
x += '<primary slot="0">%s</primary>' % sec(0, blk(0, 1, bios))
x += '<primary slot="1">%s</primary>' % sec(0, blk(1, 2, m1 + '<mapper>KONAMI_SCC</mapper><device>SCC</device>'))
if kind == 'tms':
    x += '<primary slot="2">%s</primary>' % sec(0, blk(0, 4, m3 + '<mapper>YAMAHA_SFG</mapper><device variant="YM2151">OPM</device>'))
    x += '<primary slot="3">%s</primary>' % sec(0, blk(1, 1, m3 + fdc) + blk(3, 1, '<memory size="16384">RAM</memory>') + blk(2, 1, m3))
else:
    x += '<primary slot="2">%s</primary>' % sec(0, blk(1, 2, m1 + '<mapper>ASCII8</mapper>'))
    x += '<primary slot="3">%s%s%s</primary>' % (sec(0, blk(0, 4, '<memory size="131072">RAM</memory><mapper>MSX2_RAM</mapper><device mask="0xFC" port="0xFC" size="131072">MEM_MAPPER</device>')),
        sec(1, blk(1, 2, m2 + '<mapper>ASCII16</mapper>')), sec(2, blk(1, 1, m3 + fdc)) + sec(3, blk(1, 1, m3)))
open(D + '/xml/m.xml', 'w').write('<?xml version="1.0" ?>\n' + x + '</msxConfig>\n')
