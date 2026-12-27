#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# RAM.sv and KFSDRAM.sv, both texts on one bus: every pin, READY and the read data equal on every clock, and the DE25 text
# against a strict model of the board's chip at the phase of de25/rtl/pll.sv. Then planted faults, which must fail.
# Needs verilator 5 on PATH. usage: tb/de25/pcjr_sdram.sh [ACCESSES] [PHASE_NS]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_sdram; rm -rf "$O"; mkdir -p "$O"
command -v verilator >/dev/null || { echo "pcjr_sdram.sh: needs verilator" >&2; exit 2; }
N=${1:-200000}; P=${2:-16.016}
S="rtl/KFPC-XT/HDL/RAM.sv rtl/KFPC-XT/HDL/KFSDRAM/HDL/KFSDRAM.sv"
# shellcheck disable=SC2086
python3 -I tb/de25/pcjr_pair.py "$O/de10.sv" de10 $S
# shellcheck disable=SC2086
python3 -I tb/de25/pcjr_pair.py "$O/de25.sv" de25 $S
# RAM.sv's DE10 text sets its state register with "=", which other clocked blocks read on the same edge. Quartus makes a
# register of it; a simulator may show the new value early. So the reference gets "<=" there, twice.
sed -i 's/^\([[:space:]]*state\) = \(IDLE\|next_state\);/\1 <= \2;/' "$O/de10.sv"
[ "$(grep -cE '^[[:space:]]*state <= (IDLE|INIT|next_state);' "$O/de10.sv")" = 4 ] || { echo "FAILED: pcjr_sdram, RAM.sv's state register was not found"; exit 1; }
mk() { # DIR DE25-TEXT
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style --top-module pcjr_sdram_tb \
		-Mdir "$1" -o tb tb/de25/pcjr_sdram_tb.sv "$O/de10.sv" "$2" > "$1.log" 2>&1
}
f=0
mk "$O/good" "$O/de25.sv" || { tail -20 "$O/good.log"; echo "FAILED: pcjr_sdram, does not build"; exit 1; }
r=$("$O/good/tb" +n="$N" +phase="$P" 2>&1) || :; echo "$r"; echo "$r" | grep -q '^OK$' || f=1
"$O/good/tb" +n=20000 +phase="$P" 2>&1 | grep -q '^OK$' || { echo "FAIL the unchanged text at the faults' run length"; f=1; }
plant() { # NAME SED
	sed "$2" "$O/de25.sv" > "$O/bad.sv"
	if cmp -s "$O/bad.sv" "$O/de25.sv"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	rm -rf "$O/bad"; mk "$O/bad" "$O/bad.sv" || { echo "FAIL fault '$1' does not build"; f=1; return; }
	case $("$O/bad/tb" +n=20000 +phase="$P" 2>/dev/null | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "DQM tied to 0" 's/<= {2{next_state == WAIT}}/<= 2'"'"'b00/'
plant "two start-up refreshes" "s/16'd48 + sdram_trc/16'd0 + sdram_trc/"
plant "the enable a clock early" 's/{sdram_data_width{state != WRITE}}/{sdram_data_width{next_state != WRITE}}/'
plant "a refresh the counter does not see" 's/((state == INIT_CBR_1) || (state == REFRESH))/(state == INIT_CBR_1)/'
[ $f = 0 ] && echo "PASSED: pcjr_sdram" || { echo "FAILED: pcjr_sdram"; exit 1; }
