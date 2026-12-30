#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_sdram.sh [scratch dir]: the SDRAM controller behind its clock switch against strict chips at four round trips,
# upstream's under the same bench (data and dots alone), planted faults. 4 minutes (de25/NOTES.md, "Checks")
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
W=${1:-$here/tb/de25/work/sat_sdram}; mkdir -p "$W"
T=$here/tb/de25 R=$here/de25/rtl
run() { # NAME CONTROLLER [iverilog options]
	local n=$1 c=$2; shift 2
	"${IVERILOG:-iverilog}" -g2012 -s sat_sdram_tb -o "$W/$n.vvp" "$@" "$R/pll.sv" "$R/sat_clkmux4.sv" \
		"$here/sys/de25/de25_sdram_clk.sv" "$c" "$T/sat_pll_models.sv" "$T/sat_sdram_model.sv" "$T/sat_sdram_tb.sv" 2> "$W/$n.err" ||
		{ cat "$W/$n.err"; exit 1; }
	"${VVP:-vvp}" -n "$W/$n.vvp" > "$W/$n.log" 2>&1 || :
}
S=$R/sdram1_a5.sv P=-Psat_sdram_tb
for rt in 1900 2200 3500 5400; do
	run "rt$rt" "$S" $P.MS=1 $P.RT=$rt
	grep '^PASS' "$W/rt$rt.log" || { head -12 "$W/rt$rt.log"; exit 1; }
done
tr -d '\r' < "$here/rtl/sdram1.sv" | sed -f "$T/sat_sdram_up.sed" > "$W/up_sdram1.sv"
run upstream "$W/up_sdram1.sv" -DUPSTREAM $P.MS=1 $P.SWITCH=0 "$T/sat_sdram_up.sv"
grep '^PASS' "$W/upstream.log" || { head -12 "$W/upstream.log"; exit 1; }
fault() { # NAME SED
	sed "$2" "$S" > "$W/$1.sv"; cmp -s "$S" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }
	run "$1" "$W/$1.sv" $P.MS=1
	if grep -q '^PASS' "$W/$1.log"; then echo "FAIL planted fault $1 not seen"; exit 1; fi
	echo "PASS planted fault $1 seen: $(grep -m1 FAIL "$W/$1.log")"
}
fault trcd        "s/4'd9:  if (x_rd)/4'd8:  if (x_rd)/"
fault late_data   's/if (rd_v\[5\] \&\& !rd_d\[5\]\[2\])/if (rd_v[4] \&\& !rd_d[5][2])/'
fault mask        's/c_a  = {~wbe/c_a  = {wbe/'
fault no_refresh  's/| |owe_b)/)/'
fault early_sound 's/if (pend || age\[2\]) q_s2/if (1) q_s2/'
fault open_park   's/idle\[5\] \&\& !act \&\& ready/idle[1] \&\& ready/'
