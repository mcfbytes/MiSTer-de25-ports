#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Each net and variable of the core's Verilog has the same sign, width, depth and start value with MISTER_DE25 as without
# it: the declarations that moved above their first use kept them.   usage: python3 -I tb/de25/pet_decl.py
import glob
import os
import re
import sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

OWN = {('ieeedrv_drv', 'halt_ctl')}     # a register of the port's own here, a wire upstream (de25/NOTES.md, "Disk drives")


def text(t, on):
    out, st = [], []
    for ln in t.replace('\r', '').split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', ln)
        if not m:
            if all(st):
                out.append(re.sub(r'//.*', '', ln))
        elif m.group(1) == 'endif':
            st.pop()
        elif m.group(1) == 'else':
            st[-1] = not st[-1]
        else:
            st.append((m.group(2) == 'MISTER_DE25' and on) == (m.group(1) == 'ifdef'))
    assert not st
    return re.sub(r'/\*.*?\*/', '', '\n'.join(out), flags=re.S)


def decls(t):
    d, mod = {}, ''
    for m in re.finditer(r'^\s*module\s+(\w+)|\b(?:wire|reg|logic|integer|int|bit|st_ieee_bus|rwState_t)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)'
                         r'([^;]*?)(?=;|\)\s*;|\b(?:input|output|inout)\b)', t, re.M):
        if m.group(1):
            mod = m.group(1)
            continue
        for part in re.sub(r'\([^()]*\)|\{[^{}]*\}', '', m.group(4)).split(','):
            n = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)(?:=\s*([\w\']+)\s*$)?', part)
            if n:
                d.setdefault((mod, n.group(1)), set()).add(tuple(re.sub(r'\s', '', x or '') for x in (m.group(2), m.group(3), n.group(2), n.group(3))))
    return d


bad = n = 0
for f in ['PET2001.sv'] + sorted(glob.glob('rtl/**/*.*v', recursive=True)):
    with open(f, errors='replace', newline='') as fh:
        t = fh.read()
    if 'MISTER_DE25' not in t:
        continue
    a, b = decls(text(t, False)), decls(text(t, True))
    for k in sorted(set(a) & set(b) - OWN):
        n += 1
        # a wire with its value in the declaration may be a plain net with an assign: compare the start value of the rest
        x, y = ({q[:3] for q in s[k]} for s in (a, b))
        va, vb = ({q[3] for q in s[k] if q[3]} for s in (a, b))
        if x != y or va != vb:
            bad += 1
            print('DIFF %s %s.%s: %s, with MISTER_DE25 %s' % (f, k[0], k[1], sorted(a[k]), sorted(b[k])))
    for k in sorted(set(a) - set(b)):
        print('note %s %s.%s: only without MISTER_DE25' % (f, *k))
print('%s: pet_decl, %d names, %d differ' % ('FAILED' if bad or n < 300 else 'PASSED', n, bad))
sys.exit(1 if bad or n < 300 else 0)
