#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv's DE25 text against a strict chip model and beside its DE10 text (cdi_sdram_tb.sv), then planted faults,
# each of which must fail. usage: tb/de25/cdi_sdram.sh [COMMANDS]   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/cdi_sdram; mkdir -p "$O"
iverilog -g2012 -E -DMISTER_DE25 -o "$O/de25.v" rtl/sdram.sv
# the DE10 text in the form Icarus takes: the inout reg becomes a net and a register, the states 4 bits (Icarus makes
# the unsized sums 5 bits wide inside the case items' concatenations)
iverilog -g2012 -E -o "$O/de10.p" rtl/sdram.sv
sed -e 's/^module sdram (/module sdram_de10 (/' -e 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
	-e 's/^ *assign SDRAM_nCS = 0;/reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\n&/' -e 's/SDRAM_DQ <= /dq_r <= /' \
	-e 's/SDRAM_nWE, SDRAM_DQ} <=/SDRAM_nWE, dq_r} <=/' -e 's/localparam STATE_/localparam [3:0] STATE_/' "$O/de10.p" > "$O/de10.v"
[ "$(grep -c dq_r "$O/de10.v")" = 3 ] || { echo "FAIL cdi_sdram: the DE10 text's SDRAM_DQ was not found as expected"; exit 1; }
run() {   # NAME DUT COMMANDS SEED
	iverilog -g2012 -Pcdi_sdram_tb.N="$3" -Pcdi_sdram_tb.SEED="$4" -s cdi_sdram_tb -o "$O/$1.vvp" tb/de25/cdi_sdram_tb.sv \
		tb/de25/cdi_sdram_model.sv "$2" "$O/de10.v" sys/de25/de25_sdram_clk.sv > "$O/$1.err" 2>&1 ||
		{ cat "$O/$1.err"; echo "FAIL cdi_sdram: $1 does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
for s in 1 2; do
	run "s$s" "$O/de25.v" "$N" $s
	grep -v 'finish called' "$O/s$s.log"
	grep -q '^PASS' "$O/s$s.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" "$O/de25.v" > "$O/$1.v"
	cmp -s "$O/de25.v" "$O/$1.v" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.v" 3000 1
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -m1 '^FAIL' "$O/$1.log")"; fi
}
fault refresh "REFRESH at once, as upstream"       's/ram_req_test ? CMD_ACTIVE : CMD_NOP/ram_req_test ? CMD_ACTIVE : CMD_AUTO_REFRESH/; s/busy ? CMD_AUTO_REFRESH : CMD_NOP/CMD_NOP/'
fault init    "no refresh before the mode register" 's/(reset <= 12 \&\& reset >= 4) ? CMD_AUTO_REFRESH : CMD_NOP/CMD_NOP/'
fault take    "the word taken a clock late"        's/dq_take <= state >= STATE_READY/dq_take <= state > STATE_READY/'
fault oe      "DQ driven a clock late"             's/state == STATE_CONT;/state == STATE_CONT + 1;/'
[ $fail = 0 ] && echo "cdi_sdram: PASS" || { echo "cdi_sdram: FAIL"; exit 1; }
