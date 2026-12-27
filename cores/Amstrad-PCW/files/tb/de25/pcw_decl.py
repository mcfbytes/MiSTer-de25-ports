#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Declarations were moved up under MISTER_DE25. Each name a changed core source declares must have the same sign, width,
# depth and start value with the macro and without it (reg, logic and wire count as one), and a wire that lost its
# "= value" must have an assign of the same text. The names that differ on purpose are listed below.
# usage: tb/de25/pcw_decl.py [BASE]   (default 08fe13c, upstream; needs git)
import os
import re
import subprocess
import sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else '08fe13c'
MEANT = {'PCW.sv': 'clk_sdram lock_s reset reset_sys', 'rtl/dpram.sv': 'din_d held hit hit_d mem never qa', 'rtl/pcw_core.sv': 'boot_addr dn_addr fdc_slow',
         'rtl/u765.sv': 'ram'}
# a start value that is gone: names that an assign, a port or an always_comb drives in every clock
DRIVEN = 'cpu_reg cpu_reg_set speaker resized_HShift resized_VShift'.split()


def live(text, on):
    out, st = [], []                                 # None: a condition on another macro, whose text stays
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if m and m[1] in ('ifdef', 'ifndef'): st.append((on == (m[1] == 'ifdef')) if m[2] == 'MISTER_DE25' else None)
        elif m and m[1] == 'else' and st[-1] is not None: st[-1] = not st[-1]
        elif m and m[1] == 'endif': st.pop()
        elif False not in st: out.append(l)
    assert not st
    t = re.sub(r'//.*', '', re.sub(r'/\*.*?\*/', '', '\n'.join(out), flags=re.S))
    return re.sub(r'\(\*.*?\*\)', '', t, flags=re.S)


def squeeze(s): return re.sub(r'\s+', '', s or '')


def split(body):
    depth, cur, out = 0, '', []
    for c in body:
        depth += (c in '([{') - (c in ')]}')
        if c == ',' and not depth: out.append(cur); cur = ''
        else: cur += c
    return out + [cur]


def names(t):
    d = {}
    for m in re.finditer(r'(?<![\w.])(wire|reg|logic|integer|localparam)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)([^;()]*?(?:\([^;]*)?);', t):
        for p in split(m[4]):
            n = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)\s*(=.*)?$', p, re.S)
            if n: d.setdefault(n[1], []).append((m[1], m[2] or '', squeeze(m[3]), squeeze(n[2]), squeeze(n[3])))
    return d


fails = total = 0
files = subprocess.run(['git', 'diff', '--name-only', BASE, '--', 'rtl', 'PCW.sv'], stdout=subprocess.PIPE, check=True).stdout.decode().split()
for f in files:
    text = open(f, encoding='latin-1').read()
    ta, tb = live(text, False), live(text, True)
    a, b, flat = names(ta), names(tb), squeeze(tb)
    meant = set(MEANT.get(f, '').split())
    for n in sorted(set(a) | set(b)):
        total += 1
        x, y = sorted(a.get(n, [])), sorted(b.get(n, []))
        x, y = ([('wire' if q[0] in ('reg', 'logic') else q[0],) + q[1:] for q in z] for z in (x, y))
        if x == y or n in meant: continue
        if n in DRIVEN and len(x) == len(y) == 1 and x[0][:4] == y[0][:4] and y[0][4] == '': continue
        if len(x) == len(y) == 1 and x[0][:4] == y[0][:4] and x[0][4] and not y[0][4] and 'assign' + n + x[0][4] + ';' in flat: continue
        fails += 1
        print('FAIL %s: %s is %s, and with MISTER_DE25 %s' % (f, n, x, y))
print('%d names in %d files, %d differences' % (total, len(files), fails))
print('FAILED: pcw_decl' if fails or total < 500 else 'PASSED: pcw_decl')
sys.exit(1 if fails or total < 500 else 0)
