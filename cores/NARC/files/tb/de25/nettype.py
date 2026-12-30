#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Module ports without a net type (`input logic a`, `input word_t a`, `input a`) under `default_nettype none: Quartus Prime Pro refuses
# them (Error 17440). Verilator, slang and Icarus take them.   usage: nettype.py DEFS FILE...   (DEFS: a file of -D lines; needs iverilog)
import re, subprocess, sys
defs = open(sys.argv[1]).read().split(); bad = mods = 0
for f in sys.argv[2:]:
    r = subprocess.run(['iverilog', '-E', '-g2012', *defs, '-I.', '-Isys', '-Isys/de25', '-o', '/dev/stdout', f], capture_output=True, text=True)
    t = re.sub(r'/\*.*?\*/|//[^\n]*|\(\*.*?\*\)', '', r.stdout, flags=re.S)
    if r.returncode or not r.stdout: print('FAIL nettype: %s: not read: %s' % (f, r.stderr[:200])); bad += 1
    none = False
    for m in re.finditer(r'`default_nettype\s+(\w+)|\bmodule\s+(?:automatic\s+)?(\w+)(.*?)\bendmodule\b', t, re.S):
        if m[1]: none = m[1] == 'none'; continue
        mods += 1
        body = re.sub(r'\b(function|task)\b.*?\bend\1\b', '', m[3], flags=re.S)
        ports = re.findall(r'\b(input|inout|output)\b\s*(\w*)([^,;)]*)', body) if none else []
        for d, w, rest in ports:
            if w in ('wire', 'tri') or (d == 'output' and w and (w in ('reg', 'logic', 'var') or re.match(r'\s*(\[|\w)', rest))): continue
            print('%s: %s: `%s` has no net type' % (f, m[2], ' '.join([d, w] + rest.split())))
            bad += 1
        # a `default_nettype inside the module body holds from the next module on
        for x in re.findall(r'`default_nettype\s+(\w+)', m[3]): none = x == 'none'
print('nettype: %d modules, %d findings' % (mods, bad)); sys.exit(1 if bad or not mods else 0)
