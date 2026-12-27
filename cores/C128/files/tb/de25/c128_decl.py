#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Each net and variable of the core's Verilog has the same sign, width and depth with MISTER_DE25 as without it: the
# declarations that moved to the top of their modules kept them. c128_elab.py's rule for widths rests on this.
# usage: tb/de25/c128_decl.py
import glob, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
# the start-up counter of the DE25's own start-up; two lines in place of one (de25/NOTES.md, "DDR")
CHANGED = {('sdram', 'reset'), ('video_side_by_side', 'vdc_line')}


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
    t = re.sub(r'\bfunction\b.*?\bendfunction\b', '', t, flags=re.S)     # an argument is no net
    while re.search(r'\{[^{}]*\}', t):                                            # nor is a name in a concatenation
        t = re.sub(r'\{[^{}]*\}', '', t)
    for m in re.finditer(r'^\s*module\s+(\w+)|\b(?:input\s+|output\s+|inout\s+)?(?:wire|reg|logic|integer)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)'
                         r'([^;]*?)(?=;|\)|\b(?:input|output|inout)\b)', t, re.M):
        if m.group(1):
            mod = m.group(1)
            continue
        for part in re.sub(r'\([^()]*\)|\{[^{}]*\}', '', m.group(4)).split(','):
            n = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)', part)
            if n:
                d.setdefault((mod, n.group(1)), set()).add((m.group(2), re.sub(r'\s', '', m.group(3)), re.sub(r'\s', '', n.group(2))))
    return d


bad = n = 0
for f in ['c128.sv'] + sorted(glob.glob('rtl/**/*.*v', recursive=True)):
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
print('%s: c128_decl, %d names, %d differ' % ('FAILED' if bad or n < 1000 else 'PASSED', n, bad))
sys.exit(1 if bad or n < 1000 else 0)
