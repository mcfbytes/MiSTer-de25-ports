#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The scan-out clock's selector against upstream's rules (x68k_clk_tb.sv), then planted faults, each of which must be seen.
# usage: tb/de25/x68k_clk.sh [MODES]   (default 2000)   needs iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-2000}; O=${DE25_TB_OUT:-tb/out/de25}/x68k_clk; mkdir -p "$O"
R=de25/rtl/x68k_video_clock_a5.sv
sed 's/^module x68k_video_clock /module up_video_clock /' rtl/VIDEO/x68k_video_clock.sv > "$O/up.sv"
grep -q '^module up_video_clock' "$O/up.sv"
run() { # NAME FILE MODES SEED
	iverilog -g2012 -s x68k_clk_tb -P x68k_clk_tb.N="$3" -P x68k_clk_tb.SEED="$4" -o "$O/$1.vvp" tb/de25/x68k_clk_tb.sv "$O/up.sv" "$2" > "$O/$1.log" 2>&1 &&
		vvp -n "$O/$1.vvp" >> "$O/$1.log" 2>&1
	grep -q '^PASS' "$O/$1.log"
}
bad=0
for s in 1 2 3; do run s$s $R "$N" $s || bad=1; grep -E '^(DIFF|PASS|FAIL)|rror' "$O/s$s.log" || bad=1; done
fault() { # NAME WHAT SED
	sed "$3" $R > "$O/$1.sv"
	if cmp -s $R "$O/$1.sv"; then echo "FAIL fault $1: the edit matched nothing"; bad=1; return; fi
	if run "f_$1" "$O/$1.sv" 200 1; then echo "FAIL fault $1 ($2) was not seen"; bad=1
	elif grep -q '^DIFF' "$O/f_$1.log"; then echo "ok   fault $1 ($2): $(grep -m1 '^DIFF' "$O/f_$1.log")"
	else echo "FAIL fault $1: did not run"; tail -3 "$O/f_$1.log"; bad=1; fi
}
fault rate "15 kHz and 768 dots exchanged" "s/family = 2'd2;/family = 2'd1;/"
fault lock "a switch without the locks" "s/candidate == request \&\& lock_sync\[1\] \&\& /candidate == request \&\& /"
fault drop "ready stays through a lost lock" "s/if (request != applied || !lock_sync\[1\]) ready/if (request != applied) ready/"
fault early "ready stays at a new mode" "s/if (request != applied || !lock_sync\[1\]) ready/if (!lock_sync[1]) ready/"
fault quiet "a short mode is taken" "s/^\t\t\tIDLE: if (&quiet \&\& /\t\t\tIDLE: if (/"
[ $bad = 0 ] && echo "PASSED: x68k_clk" || { echo "FAILED: x68k_clk"; exit 1; }
