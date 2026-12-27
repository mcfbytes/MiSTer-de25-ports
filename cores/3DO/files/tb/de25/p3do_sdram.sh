#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv beside rtl/sdram.sv on two strict SDRAM models (p3do_sdram_tb.sv): no limit broken, no wrong
# read, and the model catches upstream's 10 ns between two ACTIVEs. Then each planted fault must fail.
# usage: tb/de25/p3do_sdram.sh [BUS_CYCLES]   needs verilator 5; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=$(mktemp -d "${TMPDIR:-/tmp}/p3do_sdram.XXXXXX"); trap 'rm -rf "$O"' EXIT
# upstream's text for a simulator: its registered tri-state as a register and an enable, its clock output as a wire,
# its initial values in always at module scope, the state array in one always block
python3 -I - "$O/up.sv" <<'PYEOF'
import re, sys
s = open('rtl/sdram.sv').read()
def r(a, b, n=1):
    global s
    if s.count(a) != n: sys.exit('p3do_sdram: rtl/sdram.sv has %d of %r' % (s.count(a), a))
    s = s.replace(a, b)
r('module sdram\n', 'module sdram_up\n')
r('inout  reg [15: 0] SDRAM_DQ,', 'inout wire [15: 0] SDRAM_DQ,')
r('output             SDRAM_nCS,', 'output reg         SDRAM_nCS,')
r('output     [31: 0] dout,', 'output reg [31: 0] dout,')
r("\tlocalparam RASCAS_DELAY ", "\treg [15:0] dq_r; reg dq_oe = 0; assign SDRAM_DQ = dq_oe ? dq_r : 16'hzzzz;\n"
  "\treg [4:0] reset = 5'h1f; reg init_old = 0; reg lpage_opened = 0, rpage_opened = 0;\n\tlocalparam RASCAS_DELAY ")
r("\t\treg [4:0] reset = 5'h1f;\n\t\treg init_old = 0;\n", '')
r('\t\treg lpage_opened = 0,rpage_opened = 0;\n', '')
r("SDRAM_DQ <= 'Z;", 'dq_oe <= 0;')
r('SDRAM_DQ <= d;', 'dq_r <= d; dq_oe <= 1;')
i = s.index('\taltddio_out'); s = s[:i] + '\tassign SDRAM_CLK = ~clk;\n\nendmodule\n'
open(sys.argv[1], 'w').write(s)
PYEOF
run() {   # NAME DUT N
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN -GN="$3" --top-module p3do_sdram_tb --Mdir "$O/$1" -o sim \
		tb/de25/p3do_sdram_tb.sv "$2" "$O/up.sv" sys/de25/de25_sdram_clk.sv > "$O/$1.log" 2>&1 ||
		{ tail -30 "$O/$1.log"; echo "FAIL p3do_sdram: $1 does not compile"; exit 1; }
	timeout 900 "$O/$1/sim" > "$O/$1.out" 2>&1 || true
}
fail=0
run base de25/rtl/sdram_a5.sv "$N"; grep '^PASS\|^FAIL\|^DE' "$O/base.out" | tail -8; grep -q '^PASS' "$O/base.out" || fail=1
fault() {   # NAME WHAT SED
	sed "$3" de25/rtl/sdram_a5.sv > "$O/$1.sv"
	cmp -s "$O/$1.sv" de25/rtl/sdram_a5.sv && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" 6000
	m=$(grep -m1 '^FAIL read' "$O/$1.out" || sed -n 's/^DE25: \(.* state [0-9]*; .*\), longest.*/\1/p' "$O/$1.out")
	if [ -z "$m" ] || grep -q '^PASS' "$O/$1.out"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2): $m"; fi
}
fault rrd  "the right half opened at upstream's slot"   "s/rcode == C_START \&\& slot == 3'd7/rcode == C_START \&\& slot == 3'd6/"
fault ras  "an unused row closed at once"               "s/l_ok = l_age >= 3'd4/l_ok = 1'b1/"
fault ref  "no refresh before the mode"                 "s/6'd8: i_cmd <= REF/6'd8: i_cmd <= NOP/"
# one clock early proves nothing: the word then only stays on dout for longer. Two early and one late are wrong
fault early "the data register two clocks early"         "s/if (rd_q\[4\])/if (rd_q[2])/"
fault late  "the data register a clock late"             "s/reg  \[4:0\] rd_q = 5'd0/reg  [5:0] rd_q = 6'd0/; s/rd_q\[3:0\], /rd_q[4:0], /; s/if (rd_q\[4\])/if (rd_q[5])/"
fault be   "byte enables not inverted"                  "s/{~c_be, 1'b0/{c_be, 1'b0/"
[ $fail = 0 ] && echo "p3do_sdram: PASS" || { echo "p3do_sdram: FAIL"; exit 1; }
