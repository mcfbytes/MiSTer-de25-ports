#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/vm1_plm_a5.v is rtl/VM1/vm1_plm.v with each cmp({ir, mr}, {16'b..x.., 15'b..x..}), a casex whose x bits come
# through a function argument, written as mask and value. usage: python3 -I tb/de25/bk_plm.py [--write]
# Without --write: makes the text again and compares it with the file, then checks every term against the casex rule,
# on random inputs and with each bit turned over. python3 only; no simulator.
import os
import random
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
SRC, OUT = 'rtl/VM1/vm1_plm.v', 'de25/rtl/vm1_plm_a5.v'
HEAD = '// Made from rtl/VM1/vm1_plm.v by tb/de25/bk_plm.py: the x bits of the microcode matrix as masks (de25/NOTES.md). Do not edit.\n'
src = open(SRC, encoding='latin-1', newline='').read()
terms = []


def term(m):
    s = m.group(1) + m.group(2)
    terms.append(s)
    return "cmp({ir, mr}, 31'b%s, 31'b%s)" % (s.translate(str.maketrans('01x', '110')), s.replace('x', '0'))


out = re.sub(r"cmp\(\{ir, mr\}, \{16'b([01x]{16}), 15'b([01x]{15})\}\)", term, src)
out, n = re.subn(r"input \[30:0\] ai,(\s*)input \[30:0\] mi(\s*)\);.*?endfunction",
                 r"input [30:0] ai,\1input [30:0] mask,\1input [30:0] val\2);\n   cmp = (((ai ^ val) & mask) == 31'd0);\nendfunction",
                 out, flags=re.S)
out = HEAD + out
if '--write' in sys.argv:
    open(OUT, 'w', encoding='latin-1', newline='').write(out)

fails = 0


def check(ok, msg):
    global fails
    fails += not ok
    print(('ok   ' if ok else 'FAIL ') + msg)


have = open(OUT, encoding='latin-1', newline='').read()
calls = re.findall(r"cmp\(\{ir, mr\}, 31'b([01]{31}), 31'b([01]{31})\)", have)
code = re.sub(r'//[^\n]*', '', have)
check(have == out, '%s is what this script makes' % OUT)
check(n == 2 and 'casex' not in code, 'both cmp functions rewritten, no casex left')
check(len(calls) == len(terms) == len(re.findall(r'\bcmp\(\{', src)) == 497, '%d terms, every call of cmp' % len(terms))

rnd = random.Random(1)
bad = tests = 0
for s, (mask, val) in zip(terms, calls):
    mask, val = int(mask, 2), int(val, 2)
    near = [val | (rnd.getrandbits(31) & ~mask) for _ in range(20)]
    for a in near + [b ^ (1 << i) for b in near[:3] for i in range(31)] + [rnd.getrandbits(31) for _ in range(50)]:
        tests += 1
        bad += all(c == 'x' or c == b for c, b in zip(s, format(a, '031b'))) != (((a ^ val) & mask) == 0)
check(bad == 0, '%d comparisons with the casex rule, %d differences' % (tests, bad))
print('%s: bk_plm' % ('FAILED' if fails else 'PASSED'))
sys.exit(1 if fails else 0)
