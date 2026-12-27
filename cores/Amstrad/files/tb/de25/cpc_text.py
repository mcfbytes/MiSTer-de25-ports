#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Cuts the core's own text out for tb/de25/cpc_sdram_tb.sv, so that the bench cannot drift from it, and copies
# rtl/sdram.v with the power-up zeros the device gives and a simulator does not. Exits non-zero if a cut finds nothing.
# usage: tb/de25/cpc_text.py OUTDIR   -> cpc_text.vh, sdram.v
import re, sys
a = open('Amstrad.sv', newline='').read().replace('\r', '')
m = open('rtl/Amstrad_motherboard.v', newline='').read().replace('\r', '')
s = open('rtl/sdram.v', newline='').read().replace('\r', '')
def cut(t, what, pat):
    r = re.findall(pat, t, re.S)
    if len(r) != 1: sys.exit('cpc_text.py: %d matches for %s' % (len(r), what))
    return r[0]
o = ['`define MISTER_DE25',
     cut(a, 'the clock enables', r'\n(reg \[1:0\] lock_s = 0;.*?\nend)\n`else'),
     cut(a, 'ioctl_wait', r'\n`ifdef MISTER_DE25\n(assign ioctl_wait = [^\n]*)\n'),
     cut(a, 'the tape loader', r'\n(always @\(posedge clk_sys\) begin\n\treg old_tape_ack;.*?\nend)\n\ntzxplayer'),
     'assign tape_addr = %s;' % cut(a, 'tape_addr', r'\n`ifdef MISTER_DE25\n\t\.tape_addr\((\([^\n]*tape_play_addr)\),'),
     re.sub(r'\bclk\b', 'clk_sys', cut(m, 'the video latch', r'\n(reg vram_bs;.*?\nend)\n'))]
open(sys.argv[1] + '/cpc_text.vh', 'w').write('\n'.join(o) + '\n')
for x in ('reg [22:0] old_addr', 'output reg        tape_rd_ack', 'reg  [2:0] q;', 'reg        wr;'):
    if s.count(x) != 1: sys.exit('cpc_text.py: sdram.v has %d times "%s"' % (s.count(x), x))
    s = s.replace(x, x.rstrip(';') + ' = 0' + ';' * x.endswith(';'))
# Icarus 12 makes the sum of two 3-bit localparams 4 bits wide, and then no `casex` item with it matches; IEEE 1800 says 3
s, n = re.subn(r'\nlocalparam (STATE_(?:CONT|READ|READY)) ', r'\nlocalparam [2:0] \1 ', s)
if n != 3: sys.exit('cpc_text.py: %d state constants in sdram.v, not 3' % n)
open(sys.argv[1] + '/sdram.v', 'w').write('`define MISTER_DE25\n' + s)
