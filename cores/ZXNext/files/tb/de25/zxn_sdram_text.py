#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/mister/sdram.sv, the DE10's text, as module `sdram_up` for tb/de25/zxn_sdram_tb.sv, cut from the source so that the bench
# cannot drift from it, and made legal for a simulator: the `inout reg` split, the vendor's clock pin a wire, names moved above
# their use, and the device's power-up zeros. usage: python3 -I tb/de25/zxn_sdram_text.py OUTFILE
import re, sys


def sub(text, pat, new, n=1):
    text, k = re.subn(pat, lambda m: new, text, flags=re.S)
    if k != n: sys.exit('zxn_sdram_text.py: %d matches, not %d, for %s' % (k, n, pat))
    return text


s = open('rtl/mister/sdram.sv', encoding='latin1').read().replace('\r', '')
s = sub(s, r'\bmodule sdram\n', 'module sdram_up\n')
s = sub(s, r'inout  reg \[15:0\]', 'inout [15:0]')
for q in ('DQML', 'DQMH'): s = sub(s, r'output reg        SDRAM_%s' % q, 'output            SDRAM_%s' % q)   # both have an assign
s = sub(s, r"SDRAM_DQ <= 'Z;", "dq_r <= 16'hzzzz;")
s = sub(s, r'SDRAM_nWE, SDRAM_DQ\}', 'SDRAM_nWE, dq_r}')
for d in (r'localparam MODE_(?:NORMAL|RESET|LDM|PRE) +=[^\n]*\n',): s = sub(s, d, '', 4)
for d in (r"initial reset = 5'h1f;\n", r'reg \[1:0\] mode;\n', r"reg \[4:0\] reset=5'h1f;\n", r'reg  \[2:0\] state;\n', r"reg \[21:2\] last_a\[2\] = '\{'1,'1\};\n",
          r'reg  \[8:0\] rfsh_cnt;\n', r'\treg old_ref;\n', r'\treg        old_b_req;\n', r'\treg        old_a_req;\n', r'\treg \[31:0\] last_data\[2\];\n',
          r'\treg \[15:0\] data_reg;\n', r'\treg        ch0_busy;\n', r'\treg        ch1_busy;\n', r'\treg  \[2:0\] store;\n', r'\treg init_old=0;\n'): s = sub(s, d, '')
s = sub(s, r'assign SDRAM_nCS = 0;', '''localparam MODE_NORMAL = 2'b00, MODE_RESET = 2'b01, MODE_LDM = 2'b10, MODE_PRE = 2'b11;
reg [1:0] mode = 0;
reg [4:0] reset = 5'h1f;
reg [2:0] state = 0, store = 0;
reg [21:2] last_a [0:1];
reg [31:0] last_data [0:1];
reg [8:0] rfsh_cnt = 0;
reg [15:0] data_reg = 0, dq_r = 16'hzzzz;
reg old_a_req = 0, old_b_req = 0, ch0_busy = 0, ch1_busy = 0, init_old = 0;
assign SDRAM_DQ = dq_r;
initial begin last_a[0] = '1; last_a[1] = '1; last_data[0] = 0; last_data[1] = 0; {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = 7; SDRAM_A = 0; SDRAM_BA = 0; RAM_A_WAIT = 0; RAM_A_DO = 0; RAM_B_DO = 0; end
assign SDRAM_nCS = 0;''')
# Icarus 12 makes the sum of 3-bit constants wider, and then no casex item with it matches: no READ was sent
s = sub(s, r'localparam STATE_(?=[A-Z]+ +=)', 'localparam [2:0] STATE_', 5)
s = sub(s, r'altddio_out\n#\(.*?\)\nsdramclk_ddr\n\(.*?\n\);', 'assign SDRAM_CLK = ~clk;')
open(sys.argv[1], 'w').write(s)
