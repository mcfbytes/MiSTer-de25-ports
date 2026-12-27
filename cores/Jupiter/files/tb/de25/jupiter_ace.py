# SPDX-License-Identifier: GPL-3.0-or-later
# The boot bench's data (tb/de25/jupiter_boot.sh): the ROM as hex, and three made-up .ace files, each with the bytes its
# program must leave in RAM. usage: python3 -I tb/de25/jupiter_ace.py OUT
import re
import sys

O = sys.argv[1]
t = open('rtl/ace.mif').read()
t = re.sub(r'--[^\n]*', '', t[t.upper().index('BEGIN') + 5:])
rom = {}
for a, d in re.findall(r'([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f\s]+);', t):
    for i, x in enumerate(d.split()):
        rom[int(a, 16) + i] = int(x, 16)
if sorted(rom) != list(range(8192)):
    sys.exit('jupiter_ace: FAIL ace.mif gives %d addresses' % len(rom))
open(O + '/rom.hex', 'w').write('\n'.join('%02x' % rom[i] for i in range(8192)) + '\n')

END = 0x4880                                 # the dump is 2000..487F
# 4000: every register to 482A..4841, 768 stars to the screen, then the speaker, R to the tape output and the keyboard for ever
CODE = bytes.fromhex('ED734048 314048 F5 C5 D5 E5 DDE5 FDE5 08 D9 F5 C5 D5 E5 ED57 F5'
                     '210024 3E2A 77 23 7C FE27 20F7 ED5F D3FE DBFE 324248 18F5')
assert len(CODE) == 0x2F

# 256 x OUTI from 4500 (B from 0), then 256 x INI from the keyboard, the flags after each on the stack; 5A to 4842 when done
BLOCK = bytes.fromhex('31004D 0600 0EFF 210045 EDA3 F5 20FB'
                      '31004F 0600 0EFE 21004F EDA2 F5 20FB 3E5A 324248 18FE')
OUT = bytes((i * 73 + 11) & 255 for i in range(256))


def flags(val, k, b):
    # the documented flags of a block input or output instruction: b is B after it, k the sum with L or C + 1
    p = (k & 7) ^ b
    return (b & 0xA8) | (0x40 if b == 0 else 0) | (0x11 if k > 255 else 0) | (val >> 7) << 1 | (0 if bin(p).count('1') & 1 else 4)


def rle(b):
    # the format Jupiter.sv reads: ED n x is n times x, ED 00 the end; a single ED must be written as a run
    out, i = bytearray(), 0
    while i < len(b):
        n = 1
        while n < 255 and i + n < len(b) and b[i + n] == b[i]:
            n += 1
        out += bytes([0xED, n, b[i]]) if n > 3 or b[i] == 0xED else b[i:i + n]
        i += n
    return bytes(out) + b'\xED\x00'


def make(name, r, code=CODE):
    m = bytearray(END - 0x2000)
    word = {0x04: 'BC', 0x08: 'DE', 0x0C: 'HL', 0x10: 'IX', 0x14: 'IY', 0x18: 'SP', 0x1C: 'PC',
            0x24: 'BC2', 0x28: 'DE2', 0x2C: 'HL2'}
    for o, n in word.items():
        m[0x100 + o:0x102 + o] = r[n].to_bytes(2, 'little')
    m[0x100], m[0x101], m[0x120], m[0x121] = r['F'], r['A'], r['F2'], r['A2']
    m[0x130], m[0x134], m[0x138], m[0x13C], m[0x140] = 1, 0, 0, r['I'], 0x55     # IM 1, both IFF 0, I, R
    m[0x2000:0x2000 + len(code)] = code
    m[0x2500:0x2600] = OUT
    m[0xC00:0x1000] = bytes((i * 37 + 5) & 255 for i in range(1024))         # the characters, or the picture stays black
    open(O + '/' + name + '.ace', 'wb').write(rle(bytes(m)))
    sp = 0xFFFE if r['SP'] > END else r['SP']                                    # ace.sv's repair of a bad dump
    fi = (r['F2'] & 1) | (r['I'] & 0xA8) | (0 if r['I'] else 0x40)               # F after LD A,I with IFF2 0
    want = [fi, r['I']]
    for n in ('HL2', 'DE2', 'BC2'):
        want += [r[n] & 255, r[n] >> 8]
    want += [r['F2'], r['A2']]
    for n in ('IY', 'IX', 'HL', 'DE', 'BC'):
        want += [r[n] & 255, r[n] >> 8]
    want += [r['F'], r['A'], sp & 255, sp >> 8]
    assert len(want) == 24
    open(O + '/' + name + '.hex', 'w').write('\n'.join('%02x' % x for x in want) + '\n')


make('a', dict(A=0x11, F=0xD7, BC=0x2233, DE=0x4455, HL=0x6677, IX=0x8899, IY=0xAABB, SP=0x47F0, PC=0x4000,
               A2=0xCC, F2=0x29, BC2=0xDDEE, DE2=0xED01, HL2=0x1203, I=0x5A))
make('b', dict(A=0xED, F=0x00, BC=0xFFFE, DE=0xFDFC, HL=0xFBFA, IX=0xF9F8, IY=0xF7F6, SP=0xFF00, PC=0x4000,
               A2=0x01, F2=0xFE, BC2=0x0203, DE2=0x0405, HL2=0x0607, I=0x00))
make('c', dict(A=0, F=0, BC=0, DE=0, HL=0, IX=0, IY=0, SP=0x4700, PC=0x4000, A2=0, F2=0, BC2=0, DE2=0, HL2=0, I=0), BLOCK)
want = [flags(OUT[i], OUT[i] + ((i + 1) & 255), 255 - i) for i in range(256)]
want += [flags(0xDF, 0xDF + 0xFF, 255 - i) for i in range(256)]        # DF: the keyboard port with no key down
open(O + '/c.hex', 'w').write('\n'.join('%02x' % x for x in want) + '\n')
print('jupiter_ace: rom.hex, a.ace, b.ace, c.ace')
