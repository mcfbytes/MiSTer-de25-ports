#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A `reg` declared in a module's body that only a submodule's output port can drive: no statement assigns it, a named port has it
# (Error 13458 in Quartus Prime Pro).   usage: regport.py DEFS INCS FILE...   (files of -D and of -I lines; needs iverilog)
import re, subprocess, sys
args = open(sys.argv[1]).read().split() + open(sys.argv[2]).read().split()
inc = sys.argv[1].rsplit('/', 1)[0]
bad = mods = 0
for f in sys.argv[3:]:
    r = subprocess.run(['iverilog', '-E', '-g2012', *args, '-I' + inc, '-I.', '-Isys', '-Isys/de25', '-o', '/dev/stdout', f], capture_output=True, text=True)
    if r.returncode or not r.stdout: print('FAIL regport: %s: not read: %s' % (f, r.stderr[:200])); bad += 1
    t = re.sub(r'/\*.*?\*/|//[^\n]*|\(\*[^)]*?\*\)|"[^"\n]*"', '', r.stdout, flags=re.S)
    for m in re.finditer(r'\bmodule\s+(?:automatic\s+)?(\w+)(.*?)\bendmodule\b', t, re.S):
        mods += 1
        regs = set()
        for d in re.finditer(r'(?<!output)(?<!output )\breg\b\s*(?:signed\s*)?((?:\[[^\]]*\]\s*)*)([^;)]*);', m[2]):
            for n in re.sub(r'\[[^\]]*\]', '', d[2]).split(','):
                n = n.split('=')[0].strip()
                if re.fullmatch(r'\w+', n): regs.add(n)
        for n in sorted(regs):
            if re.search(r'(?<![\w.])' + n + r'\s*(\[[^\]]*\]\s*)*(<=|=(?!=)|\+\+|--)', m[2]): continue
            if re.search(r'\{[^{};]*\b' + n + r'\b[^{};]*\}\s*(<=|=(?!=))', m[2]): continue
            if not re.search(r'\.\w+\s*\(\s*' + n + r'\s*(\[[^\]]*\]\s*)?\)', m[2]): continue
            print('%s: %s: %s is a reg that no statement assigns' % (f, m[1], n)); bad += 1
print('regport: %d modules, %d findings' % (mods, bad)); sys.exit(1 if bad or not mods else 0)
