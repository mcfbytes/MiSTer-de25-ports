#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv's DE25 form against strict models of the board's two chips and beside its DE10 text (lynx_sdram_tb.sv):
# no timing violation, no wrong word, the same answer on every clock of a read. Then each planted fault must fail.
# usage: tb/de25/lynx_sdram.sh [READS]          (default 40000)   needs iverilog; env: TMPDIR
#        tb/de25/lynx_sdram.sh --table          the clock phases that pass, in the model's figures
set -eu
cd "$(dirname "$0")/../.."
table=0; [ "${1:-}" != --table ] || { table=1; shift; }
N=${1:-40000}
O=$(mktemp -d "${TMPDIR:-/tmp}/lynx_sdram.XXXXXX"); trap 'rm -rf "$O"' EXIT
iverilog -g2012 -E -DMISTER_DE25 -o "$O/de25.v" rtl/sdram.sv
# the DE10 text in the form Icarus takes: an inout reg becomes a net and a register; state starts at init's edge
iverilog -g2012 -E -o "$O/de10.p" rtl/sdram.sv
sed -e 's/^module sdram$/module sdram_de10/' -e 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
	-e 's/^assign SDRAM_nCS  = chip;/reg [15:0] dqo_r; assign SDRAM_DQ = dqo_r;\n&/' -e 's/SDRAM_DQ\( *\)<= /dqo_r\1<= /' \
	-e 's/reg  \[3:0\] state = STATE_STARTUP;/reg  [3:0] state;/' "$O/de10.p" > "$O/de10.v"
[ "$(grep -c dqo_r "$O/de10.v")" = 5 ] || { echo "FAIL lynx_sdram: the DE10 text's SDRAM_DQ was not found as expected"; exit 1; }
# newer Icarus refuses the DE10 text's use before declaration: relaxed for it where the option exists, never for the DE25 text
RELAX=; printf 'module probe; endmodule\n' > "$O/probe.v"
iverilog -g2012 -gno-strict-declaration -t null "$O/probe.v" > /dev/null 2>&1 && RELAX=-gno-strict-declaration
iverilog -g2012 -s sdram -t null "$O/de25.v" sys/de25/de25_sdram_clk.sv || { echo "FAIL lynx_sdram: the DE25 text does not compile"; exit 1; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Plynx_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $RELAX $P -s lynx_sdram_tb -o "$O/$n.vvp" tb/de25/lynx_sdram_tb.sv tb/de25/lynx_sdram_model.sv "$d" "$O/de10.v" \
		sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL lynx_sdram: $n does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
if [ $table = 1 ]; then
	for ph in 7000 8000 9000 9500 10000 10500 11000 11500 12000 12500 13000 13500 14000 14500 15000; do
		run "p$ph" "$O/de25.v" N=3000 PH=$ph
		grep -q '^PASS' "$O/p$ph.log" && echo "$ph pass" || echo "$ph -"
	done
	exit 0
fi
fail=0
for s in 1 2; do
	run "s$s" "$O/de25.v" N="$N" SEED=$s
	grep -v 'finish called' "$O/s$s.log"
	grep -q '^PASS' "$O/s$s.log" || fail=1
done
# the faults' own run length must pass without a fault, or "fails" below would say nothing
run base "$O/de25.v" N=3000
grep -q '^PASS' "$O/base.log" || { echo "FAIL lynx_sdram: the unfaulted run of the faults' length does not pass"; fail=1; }
fault() {   # NAME WHAT SED
	sed -e "$3" "$O/de25.v" > "$O/$1.v"
	cmp -s "$O/de25.v" "$O/$1.v" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.v" N=3000
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -E ' wrong; |tRCD [1-9]|setup [1-9]|precharge [1-9]|time out' "$O/$1.log" | head -1 | cut -c1-150)"; fi
}
fault twr     "WRITE to REFRESH in 2 clocks, as on the DE10" 's/STATE_WRITTEN = STATE_IDLE_3/STATE_WRITTEN = STATE_IDLE_2/'
fault trcd    "READ one clock after ACTIVE"      's/state      <= STATE_WAIT;/state      <= STATE_RW1;/'
fault start   "the DE10's start-up wait"         "s/14'd16000/14'd12100/"
fault oe      "DQ driven a clock late"           's/state == STATE_RW1 \&\& saved_wr/state == STATE_WRITTEN/'
fault early   "read data taken a clock early"    's/data_ready_delay3\[1\]/data_ready_delay3[2]/'
fault late    "one more clock in a read"         's/data_ready_delay3\[1\]/data_ready_delay3[0]/'
fault noref   "no REFRESH"                       's/refresh_count > cycles_per_refresh)/1'"'"'b0)/'
[ $fail = 0 ] && echo "lynx_sdram: PASS" || { echo "lynx_sdram: FAIL"; exit 1; }
