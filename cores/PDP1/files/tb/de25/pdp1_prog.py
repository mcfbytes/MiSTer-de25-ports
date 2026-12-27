#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Programs of our own for pdp1_run.sh, for machines the paper tapes stay away from: OUT/spacewar.mif.hex, a start-up
# memory that draws dots, reads the pads and types what the keyboard gives, and OUT/own.rim, a tape that loads a program in
# read-in mode, which then reads 700 more words off the tape and draws them.   usage: pdp1_prog.py OUT
import random, sys

OUT = sys.argv[1]
random.seed(1959)
AND, IOR, XOR, LAC, LIO, DAC, DIO, ADD, SUB, IDX, SAD, SAS, JMP = 0o02, 0o04, 0o06, 0o20, 0o22, 0o24, 0o32, 0o40, 0o42, 0o44, 0o50, 0o52, 0o60


def assemble(org, text):
    """label: op operand  -- an operand is a number, a label, or 'i label' for an indirect address"""
    rows, labels, at = [], {}, org
    for l in text.strip().split('\n'):
        l = l.split(';')[0].strip()
        if ':' in l:
            n, l = l.split(':')
            labels[n.strip()] = at
        if l.strip():
            rows.append((at, l.split()))
            at += 1
    mem = {}
    for at, w in rows:
        if w[0] == 'word':
            mem[at] = labels[w[1]] if w[1] in labels else int(w[1], 8)
        else:
            ind = w[1] == 'i'
            a = w[-1]
            mem[at] = (globals()[w[0].upper()] << 12) | ind << 12 | (labels[a] if a in labels else int(a, 8))
    return mem, labels


DRAW = ''.join('''
 lac seed
 word 661003         ; ral 2
 xor k%d
 add c1
 dac seed
 lio seed
 word 662777         ; ril 9
 and %s
 word 73%d%d07       ; dpy, a brightness
''' % (b & 1, 'near' if b % 3 == 2 else 'all', b >> 3, b & 7) for b in range(8))
boot, _ = assemble(4, '''
start:''' + DRAW + '''
 word 720011         ; the pads
 dio pads
 lac seed
 add pads
 dac seed
 word 640001         ; szf 1: no key
 jmp key
 idx n
 and few
 sas few
 jmp start
 lio seed
 word 730003         ; tyo
 jmp start
key: word 760001     ; clf 1
 word 720004         ; tyi
 word 730003         ; tyo
 jmp start
seed: word 123456
pads: word 0
n: word 0
few: word 7
k0: word 252525
k1: word 146314
c1: word 010203
all: word 777777
near: word 003777
''')
with open(OUT + '/spacewar.mif.hex', 'w') as f:
    for a in range(4096):
        f.write('%x\n' % (boot[a] if a in boot else random.getrandbits(18) if a >= 2048 else 0))

load, lab = assemble(0o3000, '''
start: word 730002   ; rpb
 dio i ptr
 lac i ptr
 word 730007         ; a dot for each word
 idx ptr
 sas end
 jmp start
again: lac first
 dac ptr
next: lio i ptr
 idx ptr
 lac i ptr
 word 730107
 word 730307
 idx ptr
 sas end
 jmp next
 jmp again
ptr: word 1000
first: word 1000
end: word 2274
''')
tape = []


def word(w):
    for s in (12, 6, 0):
        while random.random() < 0.1:                       # blank tape and rows without the eighth hole are skipped
            tape.append(random.choice((0, 0, 0o60, 0o77)))
        tape.append(0o200 | w >> s & 0o77)


for a, w in sorted(load.items()):
    word(DIO << 12 | a)
    word(w)
word(JMP << 12 | lab['start'])
for k in range(0o2274 - 0o1000):
    word(random.getrandbits(18))
tape += [0] * 20
open(OUT + '/own.rim', 'wb').write(bytes(tape))
print('own tape: %d bytes, %d words after read-in mode' % (len(tape), 0o2274 - 0o1000))
