#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# For tb/de25/c16_machine.sh: the two 6502 programs, ours, as $readmemh files. Both read and write at pseudo-random
# places for ever and write back a running sum of what they read, so one wrong read changes all that follows.
#   c16.hex    a kernal of 16 KB: the program in page $FC, which no ROM bank hides; TED, SIDs, port, I/O and all of RAM
#   drive.hex  a drive ROM of 16 KB: RAM, both VIAs (head, stepper, motor, bus, read and write mode) and the ROM
# usage: c16_prog.py OUTDIR SEED
import random
import sys

out, seed = sys.argv[1], int(sys.argv[2])
random.seed(seed)
OP = {'SEI': 0x78, 'CLD': 0xD8, 'TXS': 0x9A, 'LDX#': 0xA2, 'LDY#': 0xA0, 'LDA#': 0xA9, 'LDAz': 0xA5, 'STAz': 0x85, 'ASLz': 0x06, 'ROLz': 0x26,
      'EOR#': 0x49, 'AND#': 0x29, 'ORA#': 0x09, 'ADCz': 0x65, 'CMP#': 0xC9, 'INCz': 0xE6, 'LDAy': 0xB1, 'STAy': 0x91, 'BEQ': 0xF0, 'BNE': 0xD0,
      'BCC': 0x90, 'BCS': 0xB0, 'JMP': 0x4C, 'TAX': 0xAA, 'ROLA': 0x2A, 'LDAx': 0xBD, 'LDAa': 0xAD, 'STAa': 0x8D}


def asm(org, text):
    for final in (0, 1):
        lab = {} if not final else lab
        code = []
        for ln in text.split('\n'):
            t = ln.split(';')[0].split()
            if not t:
                continue
            if t[0].endswith(':'):
                lab[t[0][:-1]] = org + len(code)
                continue
            code.append(OP[t[0]])
            if len(t) > 1:
                v = lab.get(t[1], org) if t[1].islower() else int(t[1], 16)
                if t[0] in ('BEQ', 'BNE', 'BCC', 'BCS'):
                    d = v - (org + len(code) + 1)
                    assert not final or -128 <= d < 128
                    code.append(d & 255)
                elif t[0] in ('JMP', 'LDAx', 'LDAa', 'STAa'):
                    code += [v & 255, v >> 8]
                else:
                    code.append(v)
    return code


NEXT = '''
ASLz F0
ROLz F1
BCC n1
LDAz F0
EOR# 2D
STAz F0
n1:
LDAz F0
STAz F2
LDAz F1
STAz F3
'''
READ = '''
LDY# 00
LDAy F2
ADCz F4
ROLA
STAz F4
'''
C16 = '''
SEI
CLD
LDX# FF
TXS
LDA# %02X
STAz F0
LDA# %02X
STAz F1
LDA# 0F
STAz 00
loop:''' % (random.randrange(1, 256), random.randrange(256)) + NEXT + '''
INCz F5
LDAz F5
AND# 07
BEQ any
TAX
LDAx page
STAz F3
CMP# 00
BNE io
LDAz F2
AND# 01             ; the CPU's port: tape motor and serial bus
STAz F2
JMP any
io:
CMP# FF
BNE any
LDAz F2
AND# 1F             ; the TED's registers; the ROM switch FF3E/FF3F comes with page FF of `any`
STAz F2
any:''' + READ + '''
LDAz F3
CMP# FC             ; not over the program's copy in RAM
BEQ loop
CMP# 00
BNE wr
LDAz F2
CMP# 02             ; not over its variables
BCS loop
wr:
LDAz F4
STAy F2
JMP loop
page:
'''
DRV = '''
SEI
CLD
LDX# FF
TXS
LDA# %02X
STAz F0
LDA# %02X
STAz F1
loop:''' % (random.randrange(1, 256), random.randrange(256)) + NEXT + '''
INCz F5
LDAz F5
AND# 1F
BNE bus
LDA# 1A             ; now and then the port as the 1541 has it, or its open pins hold the serial bus low for ever
STAa 1802
LDA# 00
STAa 1800
bus:
LDAa 1800
ADCz F4
STAz F4
LDAz F5
AND# 07
TAX
LDAx page
STAz F3
CMP# 18
BCC any
LDAz F2
AND# 0F
STAz F2
any:''' + READ + '''
LDAz F3
CMP# 00
BEQ skip
LDAz F4
STAy F2
skip:
JMP loop
page:
'''


def rom(org, base, src, table, vec):
    m = [random.randrange(256) for _ in range(16384)]
    code = asm(org, src) + table
    at = org - base
    assert all(0 <= b < 256 for b in code)
    m[at:at + len(code)] = code
    for i in range(3):
        m[0x3FFA + 2 * i], m[0x3FFB + 2 * i] = vec & 255, vec >> 8
    assert len(code) <= 256 and at + len(code) < 0x3FFA
    return m


# page 0 of either table is not used by the C16's program (`any` keeps the random page)
for name, m in (('c16', rom(0xFC00, 0xC000, C16, [0x00, 0xFF, 0xFD, 0x00, 0xFE, 0xFF, 0x0C, 0xD4], 0xFC00)),
                ('drive', rom(0xC000, 0xC000, DRV, [0x1C, 0x18, 0x07, 0x1C, 0x03, 0xD0, 0x18, 0x00], 0xC000))):
    with open('%s/%s.hex' % (out, name), 'w') as f:
        f.write('\n'.join('%02x' % b for b in m) + '\n')
