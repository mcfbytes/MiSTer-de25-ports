#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Each net and variable of the core's Verilog has the same sign, width and depth with MISTER_DE25 as without it (from the C64
# port's script). tsconf_top_check.py's rule for widths rests on this and on tsconf_text.py's part A.
# usage: tb/de25/tsconf_decl.py [DIR]   a file that DIR has is read there: tsconf_top.sh's planted faults
import glob, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
CHANGED = set()


def text(t, on):   # the lines that MISTER_DE25 on or off leaves, each with its number
    out, st = [], []
    for n, ln in enumerate(t.replace('\r', '').split('\n'), 1):
        m = re.match(r'\s*`(ifdef|ifndef|else|elsif|endif)\b\s*(\w*)', ln)
        if not m:
            if all(x[0] is not False for x in st):
                out.append((n, re.sub(r'//.*', '', ln)))
        elif m[1] == 'endif':
            st.pop()
        elif m[1] in ('else', 'elsif'):
            v, own = st[-1]
            if m[2] == 'MISTER_DE25':
                st[-1] = (on, True)
            elif own:
                st[-1] = (not v, True)
        elif m[2] == 'MISTER_DE25':
            st.append((on == (m[1] == 'ifdef'), True))
        else:
            st.append((None, False))      # another macro: both arms are kept
    assert not st
    return out


def decls(t):
    t = re.sub(r'/\*.*?\*/', '', '\n'.join(x for _, x in t), flags=re.S)
    d, mod = {}, ''
    for m in re.finditer(r'^\s*module\s+(\w+)|\b(?:input\s+|output\s+|inout\s+)?(?:wire|reg|logic|integer)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)'
                         r'([^;]*?)(?=;|\)|\b(?:input|output|inout)\b)', t, re.M):
        if m[1]:
            mod = m[1]
            continue
        for part in re.sub(r'\([^()]*\)|\{[^{}]*\}', '', m[4]).split(','):
            n = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)', part)
            if n:
                d.setdefault((mod, n[1]), set()).add((m[2], re.sub(r'\s', '', m[3]), re.sub(r'\s', '', n[2])))
    return d


def main():
    bad = n = 0
    root = sys.argv[1] if len(sys.argv) > 1 else ''
    for f in ['TSConf.sv'] + sorted(glob.glob('rtl/**/*.*v', recursive=True)):
        g = os.path.join(root, f) if root else f
        t = open(g if os.path.exists(g) else f, errors='replace', newline='').read()
        if 'MISTER_DE25' not in t:
            continue
        a, b = decls(text(t, False)), decls(text(t, True))
        for k in sorted(set(a) & set(b) - CHANGED):
            n += 1
            if a[k] != b[k]:
                bad += 1
                print('FAIL %s %s.%s: %s, with MISTER_DE25 %s' % (f, k[0], k[1], sorted(a[k], key=str), sorted(b[k], key=str)))
    ok = not bad and n > 600
    print('%s: tsconf_decl, %d names, %d differ' % ('PASSED' if ok else 'FAILED', n, bad))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
