#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Two copies of rtl/sdram.sv for tb/de25/ql_sdram_tb.sv, cut from the source so that the bench cannot drift from it:
# sdram.sv is what the DE25 build reads, sdram_up.sv the DE10's text as module `sdram_up`, made legal for a simulator (the
# `inout reg` split, the vendor's clock pin a wire, three declarations moved up). Both get the device's power-up
# zeros, but for the DE25's cache_addr, which has a value of its own.
# usage: python3 -I tb/de25/ql_text.py OUTDIR
import re, sys


def branch(text, de25):          # what a build with or without MISTER_DE25 reads; the file tests no other macro
    out, live = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if not m:
            if all(live): out.append(l)
        elif m.group(1) in ('ifdef', 'ifndef'):
            if m.group(2) != 'MISTER_DE25': sys.exit('ql_text.py: a macro this script does not know: ' + l)
            live.append(de25 == (m.group(1) == 'ifdef'))
        elif m.group(1) == 'else': live[-1] = not live[-1]
        else: live.pop()
    return '\n'.join(out)


def sub(text, pat, new, n=1):
    text, k = re.subn(pat, new, text, flags=re.S)
    if k != n: sys.exit('ql_text.py: %d matches, not %d, for %s' % (k, n, pat))
    return text


ZERO = 'initial begin q = STATE_IDLE; doRefresh = 0; dtack = 0; cache_addr = 0; cache_data = 0; dout = 0; SDRAM_A = 0; SDRAM_BA = 0; end\nendmodule'
s = open('rtl/sdram.sv').read()
new = sub(branch(s, True), r'\bendmodule\b', ZERO.replace('cache_addr = 0; ', ''))
up = branch(s, False)
up = sub(up, r'\bmodule sdram \(', 'module sdram_up (')
up = sub(up, r'inout reg \[15:0\]', 'inout [15:0]')
up = sub(up, r'SDRAM_DQ <= ', 'dq_r <= ', 2)
for d in (r'\nreg \[7:0\] waitCycles;', r'\nsd_state_t waitState;', r'\nsd_state_t q /\*[^\n]*'): up = sub(up, d, '')
up = sub(up, r'\ntask doWait', '\nreg [15:0] dq_r = 16\'hzzzz;\nassign SDRAM_DQ = dq_r;\nreg [7:0] waitCycles;\nsd_state_t waitState;\nsd_state_t q;\ntask doWait')
up = sub(up, r'altddio_out\n#\(.*?\)\nsdramclk_ddr\n\(.*?\n\);', 'assign SDRAM_CLK = ~clk;')
up = sub(up, r'\bendmodule\b', 'initial sd_cmd = CMD_INHIBIT;\n' + ZERO)
open(sys.argv[1] + '/sdram.sv', 'w').write(new)
open(sys.argv[1] + '/sdram_up.sv', 'w').write(up)
