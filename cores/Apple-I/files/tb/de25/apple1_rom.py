#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# apple1_rom.py DIR: ROM, font and RAM contents of our own for tb/de25/apple1_system.sh, under upstream's names and
# sizes. The program answers the bench's text file as WozMon and BASIC would, and tests the RAM and the colour registers.
import os
import random
import sys

ECHO, HEX = 0xFFC0, 0xFFD0
OPS = {'cld': 0xD8, 'dey': 0x88, 'inx': 0xE8, 'iny': 0xC8, 'rts': 0x60, 'pha': 0x48, 'pla': 0x68, 'tya': 0x98, 'clc': 0x18, 'tay': 0xA8, 'txs': 0x9A,
       'lsr': 0x4A, 'lda#': 0xA9, 'ldy#': 0xA0, 'ldx#': 0xA2, 'cmp#': 0xC9, 'and#': 0x29, 'ora#': 0x09, 'eor#': 0x49, 'adc#': 0x69,
       'ldaz': 0xA5, 'staz': 0x85, 'incz': 0xE6, 'adcz': 0x65, 'eorz': 0x45, 'cmpz': 0xC5, 'lday': 0xB1, 'stay': 0x91,
       'bne': 0xD0, 'beq': 0xF0, 'bpl': 0x10, 'bmi': 0x30, 'bcc': 0x90,
       'lda': 0xAD, 'sta': 0x8D, 'sty': 0x8C, 'bit': 0x2C, 'jsr': 0x20, 'jmp': 0x4C, 'cmp': 0xCD, 'ldax': 0xBD}
BRANCH, WORD = ('bne', 'beq', 'bpl', 'bmi', 'bcc'), ('lda', 'sta', 'sty', 'bit', 'jsr', 'jmp', 'cmp', 'ldax')


def asm(org, size, text):
    """A line is `label:`, `op`, `op value`, `.org value` or `.text characters`; a value is a number or a label."""
    labels, out = {'ECHO': ECHO, 'HEX': HEX}, {}
    for final in (False, True):
        pc = org

        def put(*b):
            nonlocal pc
            for x in b:
                assert org <= pc < org + size and (not final or pc not in out), 'overlap at %04X' % pc
                if final:
                    out[pc] = x & 255
                pc += 1
        for ln in (x.split(';')[0].strip() for x in text.split('\n')):
            if ln.endswith(':'):
                labels[ln[:-1]] = pc
                continue
            w = ln.split()
            if not w:
                continue
            v = labels.get(w[1], 0 if not final else None) if len(w) > 1 and w[1][0] != '$' else int(w[1][1:], 16) if len(w) > 1 else None
            if w[0] == '.org':
                pc = v
            elif w[0] == '.word':
                put(v & 255, v >> 8)
            elif w[0] in BRANCH:
                assert not final or -128 <= v - pc - 2 < 128, 'branch too far: ' + ln
                put(OPS[w[0]], v - pc - 2)
            elif w[0] in WORD:
                put(OPS[w[0]], v & 255, v >> 8)
            elif v is not None:
                put(OPS[w[0]], v)
            else:
                put(OPS[w[0]])
    return [out.get(org + i, 0xEA) for i in range(size)]


def say(s):
    return '\n'.join('lda# $%02X\njsr ECHO' % (0x8D if c == '~' else ord(c) | 0x80) for c in s)


MON = '''
cld
ldx# $FF
txs
ldy# $7F
sty $D012       ; the first write only sets the port up
lda# $A7
sta $D011
sta $D013
%s
key:
lda $D011
bpl key
lda $D010
jsr ECHO
cmp# $8D
bne key
%s
lda $E000
jsr HEX
jmp $E000
.org $FFC0      ; ECHO: wait for the transmitter, then a character
bit $D012
bmi ECHO
sta $D012
rts
.org $FFD0      ; HEX: A as two digits
pha
lsr
lsr
lsr
lsr
jsr digit
pla
digit:
and# $0F
ora# $B0
cmp# $BA
bcc small
adc# $06
small:
jmp ECHO
.org $FFFA
.word $FF00
.word $FF00
.word $FF00
''' % (say('\\~'), say('~E000: '))

BAS = '''
jmp start
start:
lda# $00
staz $00
staz $02        ; the running sum
staz $04        ; 0 writes, 1 reads
pass:           ; every eighth byte of 0200 to 1FFF
lda# $02
staz $01
ldy# $00
byte:
tya
eorz $01
eor# $5A
staz $03
ldaz $04
bne check
ldaz $03
stay $00
jmp next
check:
lday $00
cmpz $03
bne wrong
clc
adcz $02
staz $02
next:
tya
clc
adc# $08
tay
bne byte
incz $01
ldaz $01
cmp# $20
bne byte
ldaz $04
bne ramok
incz $04
jmp pass
ramok:
lda# $05        ; colours and font
sta $C001
lda# $02
sta $C002
lda# $01
sta $C000
lda $C001
cmp# $05
bne wrong
lda $C002
cmp# $02
bne wrong
lda $C000
cmp# $01
bne wrong
ldx# $00        ; the ROM's first page into the sum
beq rom
wrong:
%s
halt:
jmp halt
rom:
clc
ldax $E000
adcz $02
staz $02
inx
bne rom
%s
ldaz $02
jsr HEX
%s
jmp halt
''' % (say('~?'), say('~'), say('~>'))

if __name__ == '__main__':
    D, rnd = sys.argv[1], random.Random(1976)
    os.makedirs(D, exist_ok=True)
    files = {'wozmon.hex': ['%02X' % b for b in asm(0xFF00, 256, MON)], 'basic.hex': ['%02X' % b for b in asm(0xE000, 4096, BAS)],
             'ram.hex': ['00'] * 8192, 'vga_vram.bin': ['100000'] * 2048,
             'vga_font_bitreversed.hex': ['%02X' % (0 if i // 10 == 32 else rnd.randrange(256)) for i in range(1024)]}
    for f, v in files.items():
        with open(os.path.join(D, f), 'w') as fh:
            fh.write('\n'.join(v) + '\n')
