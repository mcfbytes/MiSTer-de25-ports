#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# 8080 programs of our own for altair_machine_tb.sv, so that the bench needs none of the machine's software:
#   count   the bytes 0 to 7                lights  one of each kind of bus cycle, for single steps
#   sweep   RAM, sense switches, forever    echo    the serial port's bytes come back
#   ask     prints READY? and echoes        rand    SEED's random program with every opcode but HLT, in an endless loop
# and `ask` as the 256 bytes of the TurnMon ROM at FD00 in each FILE (turnmon_mem.v's `ram[n] = 8'hxx;` lines).
# usage: python3 -I tb/de25/altair_prog.py OUT SEED [FILE...]
import random, re, sys
OUT, SEED = sys.argv[1], int(sys.argv[2])


def ask(org):
    """prints READY? through a subroutine (so it needs the stack), then echoes for ever"""
    hi = org >> 8
    c = [0x3E, 0x03, 0xD3, 0x10, 0x3E, 0x11, 0xD3, 0x10, 0x31, 0x00, 0xFC, 0x21, 0x40, hi]      # reset, SP FC00, HL text
    loop = len(c)
    c += [0x7E, 0xB7, 0xCA, 0x1C, hi, 0xCD, 0x30, hi, 0x23, 0xC3, loop, hi]                      # MOV A,M ORA A JZ .. CALL
    assert len(c) <= 0x1C
    c += [0] * (0x1C - len(c))
    c += [0xDB, 0x10, 0x0F, 0xD2, 0x1C, hi, 0xDB, 0x11, 0xCD, 0x30, hi, 0xC3, 0x1C, hi]          # wait for a byte, echo
    c += [0] * (0x30 - len(c))
    c += [0x47, 0xDB, 0x10, 0x0F, 0x0F, 0xD2, 0x31, hi, 0x78, 0xD3, 0x11, 0xC9]                  # send A when TDRE
    c += [0] * (0x40 - len(c))
    c += list(b'READY?\0')
    return bytes(c + [0] * (256 - len(c)))


def rand(rng):
    """the code at 0080 to 13FF, data at 1800 to 1FFF and the stack at FB00; every pointer is set before it is used"""
    m = bytearray(0x2000)
    for v in range(8, 64, 8):
        m[v:v + 3] = bytes([0x3C, 0xC9, 0])                 # RST n: INR A, RET
    m[0x40:0x44] = bytes([0x80, 0x07, 0x27, 0xC9])          # a subroutine: ADD B, RLC, DAA, RET
    m[0:3] = bytes([0xC3, 0x80, 0x00])
    for i in range(0x1800, 0x2000):
        m[i] = rng.randrange(256)
    p, seen = 0x80, set()

    def put(*b):
        nonlocal p
        for x in b:
            m[p] = x
            p += 1
        seen.add(b[0])

    def ptr(op):
        a = 0x1800 + rng.randrange(0x7FF) if rng.random() < .8 else 0xFB80 + rng.randrange(0x20)
        put(op, a & 255, a >> 8)
    put(0x31, 0x70, 0xFB)
    alu = [o for o in range(0x80, 0xC0) if o & 7 != 6]
    reg = [0x04, 0x05, 0x0C, 0x0D, 0x14, 0x15, 0x1C, 0x1D, 0x24, 0x25, 0x2C, 0x2D, 0x3C, 0x3D, 0x07, 0x0F, 0x17, 0x1F, 0x27, 0x2F, 0x37, 0x3F,
           0x09, 0x19, 0x29, 0x39, 0x03, 0x13, 0x23, 0x0B, 0x1B, 0x2B, 0xEB, 0x00, 0xF3, 0xFB] + \
          [o for o in range(0x40, 0x80) if o & 7 != 6 and o & 0x38 != 0x30]
    while p < 0x1300:
        k = rng.randrange(18)
        if k < 5: put(rng.choice(alu))
        elif k < 9: put(rng.choice(reg))
        elif k == 9: put(rng.choice([0x06, 0x0E, 0x16, 0x1E, 0x26, 0x2E, 0x3E, 0xC6, 0xCE, 0xD6, 0xDE, 0xE6, 0xEE, 0xF6, 0xFE]), rng.randrange(256))
        elif k == 10:                                       # memory through HL
            ptr(0x21)
            for _ in range(3):
                put(rng.choice([0x34, 0x35, 0x70, 0x71, 0x72, 0x73, 0x77, 0x46, 0x4E, 0x56, 0x5E, 0x7E] + list(range(0x86, 0xC0, 8))))
            put(0x36, rng.randrange(256)); put(rng.choice([0x74, 0x75])); put(rng.choice([0x66, 0x6E]))
        elif k == 11:
            q = rng.choice([0x01, 0x11])
            ptr(q); put(q + 1 if rng.random() < .5 else q + 9)      # STAX, LDAX
        elif k == 12: ptr(rng.choice([0x32, 0x3A, 0x22, 0x2A]))
        elif k == 13:
            a = rng.choice([0xC5, 0xD5, 0xE5, 0xF5]); put(a)
            if rng.random() < .5: put(0xE3)
            put(rng.choice([0xC1, 0xD1, 0xE1, 0xF1]))
        elif k == 14:                                       # a jump forward, taken or not; what it skips is a NOP or two
            n = rng.randrange(3); t = p + 3 + n
            put(rng.choice([0xC3, 0xC2, 0xCA, 0xD2, 0xDA, 0xE2, 0xEA, 0xF2, 0xFA]), t & 255, t >> 8)
            for _ in range(n): put(0)
        elif k == 15:
            r = rng.randrange(4)
            if r == 0: put(rng.choice([0xC7, 0xCF, 0xD7, 0xDF, 0xE7, 0xEF, 0xF7, 0xFF][1:]))
            elif r == 1: put(0xCD, 0x40, 0)
            elif r == 2: put(rng.choice([0xC4, 0xCC, 0xD4, 0xDC, 0xE4, 0xEC, 0xF4, 0xFC]), 0x40, 0)
            else:                                           # a conditional RET: its target is what follows, POP drops an untaken one
                t = p + 6; put(0x01, t & 255, t >> 8); put(0xC5); put(rng.choice([0xC0, 0xC8, 0xD0, 0xD8, 0xE0, 0xE8, 0xF0, 0xF8]))
                put(0xC1)
                put(0x31, 0x70, 0xFB)
        elif k == 16:
            if rng.random() < .5: put(0xDB, rng.choice([0xFF, 0x10, 0x11, 0x40]))
            else: put(0xD3, rng.choice([0x11, 0x42, 0xFF]))
        else:
            t = p + 4
            put(0x21, t & 255, t >> 8); put(0xE9)           # PCHL
            put(0x21, 0x60, 0xFB); put(0xF9); put(0x31, 0x70, 0xFB)
    put(0xC3, 0x80, 0x00)
    return bytes(m[:0x2000]), len(seen)


T = {'count': bytes(range(8)),
     'lights': bytes([0x3A, 0x40, 0, 0x32, 0x41, 0, 0x31, 0x40, 0xFB, 0xE5, 0xE1, 0xDB, 0x10, 0xD3, 0x10, 0xFB, 0x76]),
     'sweep': bytes([0x31, 0xF0, 0xFB, 0x21, 0, 0x10, 0xDB, 0xFF, 0x86, 0x77, 0xD3, 0xFF, 0x57, 0xF5, 0x1A, 0xD1, 0x23, 0x7C, 0xE6, 0x0F, 0xF6, 0x10,
                     0x67, 0xC3, 0x06, 0]),
     'echo': bytes([0x3E, 3, 0xD3, 0x10, 0x3E, 0x11, 0xD3, 0x10, 0xDB, 0x10, 0x1F, 0xD2, 8, 0, 0xDB, 0x11, 0xD3, 0x11, 0xC3, 8, 0]),
     'ask': ask(0)}
T['rand'], n = rand(random.Random(SEED))
for name, b in T.items():
    open(f'{OUT}/{name}.prog', 'wb').write(b)
rom = ask(0xFD00)
for f in sys.argv[3:]:
    t, k = re.subn(r"\bram\[(\d+)\] = 8'h[0-9a-fA-F]{2}", lambda m: "ram[%s] = 8'h%02x" % (m[1], rom[int(m[1])]), open(f).read())
    if k != 256:
        sys.exit('FAIL altair_prog: %s: %d TurnMon bytes' % (f, k))
    open(f, 'w').write(t)
print('altair_prog: seed %d, %d of the opcodes used first in an instruction; TurnMon replaced in %d files' % (SEED, n, len(sys.argv) - 3))
