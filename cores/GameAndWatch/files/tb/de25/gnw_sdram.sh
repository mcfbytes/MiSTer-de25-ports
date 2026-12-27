#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The SDRAM controller under the core's picture reader against the strict chip model (gnw_sdram_tb.sv), and planted faults.
# usage: tb/de25/gnw_sdram.sh [--table]   (needs iverilog >= 12)   --table: the phase window for four round trips
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gnw_sdram; mkdir -p "$O"; O=$(cd "$O" && pwd)
fails=0
# run NAME CONTROLLER PARAMS...: prints PASS or FAIL as the bench did, NONE when it did not get that far
run() {
	n=$1 c=$2; shift 2; P=""
	for p in "$@"; do P="$P -Pgnw_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s gnw_sdram_tb -o "$O/$n.vvp" tb/de25/gnw_sdram_tb.sv tb/de25/gnw_sdram_model.sv "$c" \
		de25/rtl/image_fifo.sv rtl/video/rgb_controller.sv sys/de25/de25_sdram_clk.sv > "$O/$n.log" 2>&1 &&
		vvp -n "$O/$n.vvp" >> "$O/$n.log" 2>&1 || true
	if grep -q '^PASS' "$O/$n.log"; then echo PASS; elif grep -q '^FAIL' "$O/$n.log"; then echo FAIL; else echo NONE; fi
}
arm() {
	want=$1; shift; got=$(run "$@")
	[ "$got" = "$want" ] && r=ok || { r=FAIL; fails=$((fails + 1)); }
	echo "$r $1: $got, expected $want"; grep '^gnw_sdram\|^FAIL' "$O/$1.log" | head -4 | sed 's/^/     /'
}
S=de25/rtl/sdram_burst.sv
if [ "${1:-}" = --table ]; then
	for rt in 3000 4000 5000 5500; do
		printf 'round trip %s ps:' "$rt"
		for ph in 2000 2500 3000 3500 4000 4500 5085 5500 6000 6500 7000 7500 8000 8500 9000; do
			printf ' %s=%s' "$ph" "$(run "t_${rt}_$ph" $S PH=$ph XRET=$rt LINES=12 WRITES=100)"
		done; echo
	done; exit 0
fi
mut() { sed "$2" $S > "$O/$1.sv"; cmp -s $S "$O/$1.sv" && { echo "FAIL mutant $1 changes nothing"; exit 1; }; return 0; }
arm PASS native $S
arm PASS crt $S CRT=1 LINES=240
# CL3, not built: the reader's next request follows a later last word, 37 spare clocks and 1 (gnw_linebudget.py)
arm PASS cl3 $S CL=3 LINES=60 SPARE=38
mut m_tras 's/CYCLES_ACTIVE_TO_WRITE = 15.d4/CYCLES_ACTIVE_TO_WRITE = 15'"'"'d2/'
mut m_page 's/p0_rd_req \&\& ~burst_goes_on/p0_rd_req/'
mut m_late 's/^\( *\)dq_in  <= SDRAM_DQ;/\1dq_in  <= dq_d; dq_d <= SDRAM_DQ;/; s/^  reg \[15:0\] dq_in = 16.d0;/&\n  reg [15:0] dq_d;/'
mut m_trfc 's/CYCLES_FOR_AUTOREFRESH = 15.d8/CYCLES_FOR_AUTOREFRESH = 15'"'"'d6/'
arm PASS base $S LINES=4       # the length of the faults below
arm FAIL m_tras "$O/m_tras.sv" LINES=4
arm FAIL m_page "$O/m_page.sv" LINES=20
arm FAIL m_late "$O/m_late.sv" LINES=4
arm FAIL m_trfc "$O/m_trfc.sv" LINES=4
arm FAIL phase0 $S PH=1000 LINES=4
[ $fails = 0 ] && echo "PASSED gnw_sdram" || { echo "FAILED gnw_sdram: $fails"; exit 1; }
