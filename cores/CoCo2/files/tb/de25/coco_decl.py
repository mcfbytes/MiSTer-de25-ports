#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Each net and variable of the core's Verilog has the same sign, width, depth and start value with MISTER_DE25 as without
# it: the declarations that moved to the top of their modules kept them. Names with a reason to differ are in CHANGED.
# usage: tb/de25/coco_decl.py
import glob, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
# a constant without the ADC; read in another net's start expression here, not declared twice; its power-up 0 written out
CHANGED = {('emu', 'adc_cassette_bit'), ('emu', 'sound'), ('wd1793', 'spt_addr')}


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
    for m in re.finditer(r'^\s*module\s+(\w+)|\b(?:input\s+|output\s+|inout\s+)?(?:wire|reg|logic|integer)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)'
                         r'([^;]*?)(?=;|\)|\b(?:input|output|inout)\b)', t, re.M):
        if m.group(1):
            mod = m.group(1)
            continue
        for part in re.sub(r'\([^()]*\)|\{[^{}]*\}', '', m.group(4)).split(','):
            n = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)(?:=\s*([0-9\'a-zA-Z]+)\s*$)?', part)
            if n:
                d.setdefault((mod, n.group(1)), set()).add((m.group(2), re.sub(r'\s', '', m.group(3)), re.sub(r'\s', '', n.group(2)), n.group(3) or ''))
    return d


bad = n = 0
for f in ['CoCo2.sv'] + sorted(glob.glob('rtl/**/*.*v', recursive=True)):
    with open(f, errors='replace', newline='') as fh:
        t = fh.read()
    if '`ifdef MISTER_DE25' not in t and '`ifndef MISTER_DE25' not in t:
        continue
    a, b = decls(text(t, False)), decls(text(t, True))
    for k in sorted(set(a) & set(b) - CHANGED):
        n += 1
        if a[k] != b[k]:
            bad += 1
            print('FAIL %s %s.%s: %s, with MISTER_DE25 %s' % (f, k[0], k[1], sorted(a[k], key=str), sorted(b[k], key=str)))
print('%s: coco_decl, %d names, %d differ' % ('FAILED' if bad or n < 300 else 'PASSED', n, bad))
sys.exit(1 if bad or n < 300 else 0)
