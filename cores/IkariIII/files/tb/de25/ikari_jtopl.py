#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes de25/rtl/jtopl_ce.v: the core's jtopl with an enable `ce` on every register, for the DE10's made clock clk_4M (de25/NOTES.md,
# "One clock"). Nothing else changes.   usage: python3 -I tb/de25/ikari_jtopl.py [--check]
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
OUT = 'de25/rtl/jtopl_ce.v'
SRC = 'acc csr div lfo pm eg_cnt eg_comb eg_ctrl eg_final eg_pure eg_step eg exprom logsin mmr op pg_comb pg_inc pg_sum pg_rhy pg reg reg_ch slot_cnt sh_rst sh single_acc timers noise'.split()
def ce(name, t):
    want = len(re.findall(r'always\s*@\s*\(\s*posedge', t))
    t, ports = re.subn(r'(\binput\s+clk\s*,)', r'\1 input ce,', t)
    t, pins = re.subn(r'\.clk(\s*)\((\s*)clk(\s*)\)', r'.clk\1(\2clk\3), .ce(ce)', t)
    t, plain = re.subn(r'(always\s*@\s*\(posedge clk\))', r'\1 if(ce)', t)
    # an asynchronous reset stays outside the enable
    t, resets = re.subn(r'(always @\(posedge clk, posedge rst\)(?:(?!\belse\b).)*?if\( rst \)(?:(?!\belse\b).)*)\belse\b', r'\1else if(ce)', t, flags=re.S)
    if plain + resets != want: sys.exit('%s: %d clocked blocks, %d changed' % (name, want, plain + resets))
    if (pins or want) and not ports: sys.exit('%s: no clock port found' % name)
    return t
out = ['// SPDX-License-Identifier: GPL-3.0-or-later\n// Written by tb/de25/ikari_jtopl.py from rtl/jtopl/hdl/ (Jose Tejada Gomez): every register with the enable `ce`. Do not edit.\n']
for f in ['jtopl_' + s for s in SRC] + ['jtopl']:
    p = 'rtl/jtopl/hdl/%s.v' % f
    out.append('// ---- %s\n%s\n' % (p, ce(p, open(p, encoding='latin-1').read())))
text = '\n'.join(out)
if '--check' in sys.argv:
    ok = open(OUT, encoding='latin-1').read() == text
    print('ikari_jtopl: %s' % ('PASS' if ok else 'FAIL, %s is not what the script writes' % OUT)); sys.exit(not ok)
open(OUT, 'w', encoding='latin-1').write(text)
