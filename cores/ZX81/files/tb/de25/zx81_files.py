# SPDX-License-Identifier: GPL-3.0-or-later
# The boot bench's data (tb/de25/zx81_boot.sh): the ROM as hex, and made-up .p, .o, .col and .chr files. The .p runs
# machine code that leaves its results at 6000, which `want.hex` holds. usage: python3 -I tb/de25/zx81_files.py OUT
import re
import sys

O = sys.argv[1]
t = open('rtl/zx8x.mif').read()
t = re.sub(r'--[^\n]*', '', t[t.upper().index('BEGIN') + 5:])
rom = {}
for a, d in re.findall(r'([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f\s]+);', t):
    for i, x in enumerate(d.split()):
        rom[int(a, 16) + i] = int(x, 16)
if sorted(rom) != list(range(12288)):
    sys.exit('zx81_files: FAIL zx8x.mif gives %d addresses' % len(rom))
rom = bytes(rom[i] for i in range(12288))
open(O + '/rom.hex', 'w').write('\n'.join('%02x' % x for x in rom) + '\n')
# the two places the core's load patch replaces, and where it returns to
if rom[0x347:0x34A] != b'\xCD\x4C\x03' or rom[0x2203:0x2206] != b'\xC3\x83\x02' or rom[0x207] != 0x21:
    sys.exit('zx81_files: FAIL the ROM is not the one the load patch was read against')

CODE = bytes.fromhex(
    '210000 110000'                               # DE = the sum of the ZX81 ROM's 8192 bytes
    '7E 83 5F 3001 14 23 7C FE20 20F4'
    'ED530060'                                    # to 6000
    '3E08 D3DF 3E0F D30F DB0F 320260'             # PSG register 8 (volume A) = 0F, read back to 6002
    '3E07 D3DF 3E3E D30F 3E00 D3DF 3E40 D30F'     # tone A on, its period
    '3E5A 320020 AF 3A0020 320360'                # the 8 KB low RAM, to 6003
    '3E3C 3200C0 AF 3A00C0 320460'                # CHROMA81's RAM, to 6004
    '3E A7 320084 AF 3A0084 320560'               # QS CHRS' RAM, to 6005
    '210660 34 18FD')                             # count at 6006 for ever


def w(x):
    return bytes([x & 255, x >> 8])


def line(n, b):
    return bytes([n >> 8, n & 255]) + w(len(b) + 1) + b + b'\x76'


# line 1: REM and the code, from 16514; line 2: RAND USR 16514, the number also as five bytes of floating point
prog = line(1, b'\xEA' + CODE) + line(2, b'\xF9\xD4\x1D\x22\x21\x1D\x20\x7E\x8F\x01\x04\x00\x00')
dfile = 0x407D + len(prog)
varz = dfile + 25
eline = varz + 1
m = bytearray(0x407D - 0x4009)


def put(a, b):
    m[a - 0x4009:a - 0x4009 + len(b)] = b


put(0x400A, w(2) + w(dfile) + w(dfile + 1) + w(varz) + w(0) + w(eline) + w(eline - 1) + w(0) + w(eline) + w(eline))
put(0x401F, w(0x405D) + b'\x00\x02' + w(0) + b'\xFF\xFF\xFF\x37' + w(0x407D) + w(0) + b'\x00' + w(0) + w(0x0C8D) + w(0))
put(0x4034, b'\xFF\xFF' + w(0) + b'\xBC\x21\x18\x40' + bytes(32) + b'\x76')
p = bytes(m) + prog + b'\x76' * 25 + b'\x80'
assert len(p) == eline - 0x4009 and prog[5:5 + len(CODE)] == CODE and 0x407D + 5 == 16514
open(O + '/test.p', 'wb').write(p)
# a ZX80 file is copied to 4000. Only the copy is checked, so past the system variables it is a pattern
open(O + '/test.o', 'wb').write(rom[0x2000:0x2028] + bytes((i * 29 + 7) & 255 for i in range(600)))
open(O + '/test.col', 'wb').write(bytes((i * 13 + 1) & 255 for i in range(1024)) + b'\x0F')
open(O + '/test.chr', 'wb').write(bytes((i * 7 + 3) & 255 for i in range(1024)))
s = sum(rom[:0x2000]) & 0xFFFF
open(O + '/want.hex', 'w').write('\n'.join('%02x' % x for x in w(s) + b'\x0F\x5A\x3C\xA7') + '\n')
print('zx81_files: rom.hex, test.p (%d bytes), test.o, test.col, test.chr; ROM sum %04X' % (len(p), s))
