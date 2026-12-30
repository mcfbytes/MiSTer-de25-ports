#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The DE10 text of the core for the simulator: a copy of its top file in which each made clock rises in the same instant as clk_sys.

On the DE10 clk_18M, clk_6M, clk_4M (or clk_20M) are registers used as clocks. Timing analysis makes their users take what stood before the
clk_sys edge; a simulator that runs a clock through a register gives them what came after it. Here each use as a clock gets
clk_sys gated by the coming value, the same edge without the step in between; uses as data keep the register.
usage: tb/de25/snk_ref.py TOP.sv OUT.sv
"""
import re, sys
t = open(sys.argv[1], encoding='latin-1', newline='').read().replace('\r\n', '\n')
if t.count('/*') != t.count('*/'): sys.exit('snk_ref: comments')
names = [n for n in ('clk_4M', 'clk_6M', 'clk_18M', 'clk_20M') if re.search(r'\b%s\s*<=' % n, t)]
gates, total = [], 0
for n in names:
    use = 0
    for pat in (r'(\.(?:clk|clock_[ab]|CLK|i_clk)\s*\(\s*)%s(\s*\))', r'(posedge\s+)%s(\b)', r'(\bsnk68_reset\s+\w+\s*\(\s*)%s(\s*,)', r'(\balpha68k_reset\s+\w+\s*\(\s*)%s(\s*,)'):
        t, k = re.subn(pat % n, r'\1%s_ck\2' % n, t); use += k
    if use:
        m = re.search(r'\b%s\s*<=\s*\(\s*(\w+)\s*==\s*0\s*\)\s*;' % n, t)
        # Time Soldiers' CPU clock has two dividers and stops in a pause; its own look-ahead net says when it will rise
        coming = 'sprite_cpu_edge' if n == 'clk_20M' and 'wire sprite_cpu_edge' in t else '(%s == 0)' % m.group(1) if m else sys.exit('snk_ref: how %s is made' % n)
        gates.append('reg g_%s = 1; always @(negedge clk_sys) g_%s <= %s && !%s; wire %s_ck = clk_sys & g_%s;' % (n, n, coming, n, n, n))
    total += use
    print('snk_ref: %s drives %d clock pins' % (n, use))
# T80pa has no port Stop, and HALT_n is an output: Quartus 17 lets both pass
t = re.sub(r'\.Stop\s*\(\),', '', t); t = re.sub(r'\.HALT_n\s*\(\s*1\'b1\s*\)', '.HALT_n()', t)
# the framework's port list: its HPS_BUS carries the download player's lanes
t, k = re.subn(r'\bmodule emu\s*\(.*?\n\);', 'module emu\n(\n`include "sys/emu_ports.vh"\n);', t, count=1, flags=re.S)
if k != 1: sys.exit('snk_ref: the port list')
i = t.index('screen_rotate screen_rotate')
t = t[:i] + '\n'.join(gates) + '\n' + t[i:]
# the gated names are used above their making
heads = 'wire ' + ', '.join('%s_ck' % n for n in names if '%s_ck' % n in t) + ';\n' if gates else ''
t = re.sub(r'wire (clk_\w+_ck) = ', r'assign \1 = ', t)
j = t.index('///////// Default values')
t = t[:j] + heads + t[j:]
if names and total < 5: sys.exit('snk_ref: too few')      # Search And Rescue has no made clock: its enables come from rtl/clocking/
open(sys.argv[2], 'w', encoding='latin-1').write(t)
