#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes into OUT what tb/de25/pet_bench.sh gives a simulator (no simulator runs here): OUT/files and OUT/defs from
# PET2001_DE25.qsf, OUT/src with copies of the core's Verilog that can be simulated, the .mif files as OUT/*.hex.
# The copies differ from the build's text only in: T65's pin names (as GHDL's netlist spells them), .mif names,
# and, with --fast, the two long start-up counters.   usage: python3 -I tb/de25/pet_prep.py OUT [--fast]   (after GHDL has written OUT/t65_nl.v)
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.chdir(ROOT)
sys.path.insert(0, os.path.join(ROOT, 'de25', 'tools'))
import qfiles  # noqa: E402

O, FAST = sys.argv[1], '--fast' in sys.argv
os.makedirs(O + '/src', exist_ok=True)


def once(s, a, b, what):
    if s.count(a) != 1:
        sys.exit('FAIL pet_prep: %s: %d times, not once' % (what, s.count(a)))
    return s.replace(a, b)


def mif(path):
    t = re.sub(r'--[^\n]*|%[^%]*%', '', open(path).read())
    depth = int(re.search(r'DEPTH\s*=\s*(\d+)', t).group(1))
    if not re.search(r'ADDRESS_RADIX\s*=\s*HEX', t) or not re.search(r'DATA_RADIX\s*=\s*HEX', t):
        sys.exit('FAIL pet_prep: %s is not in hex' % path)
    m = {}
    for a, b, v in re.findall(r'\[?\s*([0-9A-Fa-f]+)(?:\s*\.\.\s*([0-9A-Fa-f]+)\s*\])?\s*:\s*([0-9A-Fa-f ]+);', t):
        v = [int(x, 16) for x in v.split()]
        n = int(b, 16) - int(a, 16) + 1 if b else len(v)
        for i in range(n):
            m[int(a, 16) + i] = v[i % len(v)]
    if sorted(m) != list(range(depth)):
        sys.exit('FAIL pet_prep: %s does not cover its %d addresses' % (path, depth))
    return ''.join('%02x\n' % m[i] for i in range(depth))


# GHDL's netlist of T65: the spelling of its names differs between versions, and some are escaped (\\DEBUG[A], \\a.b)
nl = open(O + '/t65_nl.v').read()
nl = re.sub(r'\\DEBUG\[(\w)\] ', r'DEBUG_\1 ', re.sub(r'(?i)\bmodule t65\b', 'module t65', nl))
nl = re.sub(r'\\?\bdo\b', 'do_o', re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', nl))
PINS = {}
for d in re.findall(r'(?:input|output)\s+(?:\[[^]]+\]\s*)?(\w+)', re.search(r'module t65\s*\((.*?)\);', nl, re.S).group(1)):
    PINS[d.lower().replace('do_o', 'do')] = d
if len(PINS) < 20 or '\\' in nl:
    sys.exit('FAIL pet_prep: the netlist of T65 is not as expected')


def t65(m):
    s = re.sub(r'\.(\w+)(\s*\()', lambda p: '.' + PINS[p.group(1).lower()] + p.group(2), m.group(0))
    return s.replace('T65', 't65', 1)


ent = qfiles.parse('PET2001_DE25.qsf', ROOT)
out, roms = [], set()
for f in (e.value for e in ent if e.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')):
    if f.startswith('sys/') or f == 'de25/de25_top.sv':
        out.append(os.path.join(ROOT, f))
        continue
    s = open(f, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    s = re.sub(r'\bT65\s+\w+\s*\(.*?\);', t65, s, flags=re.S)
    for r in re.findall(r'"([^"\n]*\.mif)"', s):
        h = os.path.basename(r)[:-4] + '.hex'
        open(O + '/' + h, 'w').write(mif(r))
        roms.add(h)
        s = s.replace(r, h)
    if FAST and f == 'PET2001.sv':
        s = once(s, 'integer     initRESET = 10000000;', 'integer     initRESET = 1000;', 'initRESET')
    if FAST and f.endswith('/ieeedrv_drv.sv'):
        s = once(s, "drv_reset_cnt <= '1;", "drv_reset_cnt <= 24'd4000;", 'drv_reset_cnt')
    n = O + '/src/' + os.path.basename(f)
    open(n, 'w').write(s)
    out.append(n)
if len(roms) != 5:
    sys.exit('FAIL pet_prep: %d .mif files, 5 expected' % len(roms))
open(O + '/files', 'w').write('\n'.join(out) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + e.value for e in ent if e.kind == 'VERILOG_MACRO') + '\n')
open(O + '/build_id.v', 'w').write('`define BUILD_DATE "000000"\n')
# `do` and `break` are words of SystemVerilog
open(O + '/t65.v', 'w').write('`begin_keywords "1364-2005"\n' + nl + '\n`end_keywords\n')
print('pet_prep: %d files, %d ROMs' % (len(out), len(roms)))
