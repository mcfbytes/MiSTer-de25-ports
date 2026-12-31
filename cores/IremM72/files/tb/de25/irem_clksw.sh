#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change between the three clock sets (irem_clksw_tb.sv on de25/rtl/pll.sv): no short pulse, no gap while the SDRAM works, the
# right rate and phase after every change; the stand-ins' numbers are those of de25/core_mhz, vid_mhz and vid_alt_mhz; planted faults.
# usage: tb/de25/irem_clksw.sh   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irem_clksw; mkdir -p "$O"; fail=0
for f in core_mhz:de25_pll_core vid_mhz:de25_pll_vid vid_alt_mhz:de25_pll_vid_alt; do
	want=$(awk '{split($3, a, "@"); sub("ps", "", a[2]); printf ".HALF(%d), .P(%s)", 500000 / $1, a[2]; if ($1 != a[1] || $1 / $2 < 2.99999 || $1 / $2 > 3.00001) printf " UNLIKE"}' "de25/${f%%:*}")
	grep -A2 "^module ${f#*:}(" tb/de25/irem_clk_models.sv | grep -qF "$want" || { echo "FAIL irem_clksw: the stand-in of ${f#*:} is not de25/${f%%:*}: $want"; fail=1; }
done
# a PLL at a bottom IO96B site (X63_Y0) takes CLK_50M and the por count, one at an HVIO site PLL_REFCLK and PLL_REFRST
for p in pll_core pll_57 pll_60; do
	s=$(sed -n "s/^set_location_assignment \(IOPLL_[A-Z0-9_]*\) .*|emu|pll|$p|.*/\1/p" IremM72_DE25.qsf); [ -n "$s" ] || { echo "FAIL irem_clksw: no site of $p"; fail=1; }
	case $s in IOPLL_X63_Y0_*) r="refclk(refclk),rst(por" ;; *) r="refclk(refclk_u),rst(rst_u" ;; esac
	grep "^de25_pll_[a-z_]* *$p *(" de25/rtl/pll.sv | tr -d ' .' | grep -qF "$r" || { echo "FAIL irem_clksw: $p at $s has the wrong reference"; fail=1; }
done
run() { iverilog -g2012 -s irem_clksw_tb -P"irem_clksw_tb.DS=$3" -P"irem_clksw_tb.LATE=$4" -o "$O/$1.vvp" "$2" tb/de25/irem_clk_models.sv tb/de25/irem_clksw_tb.sv > "$O/$1.err" 2>&1 || { cat "$O/$1.err"; exit 1; }
	timeout 300 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true; }
P=de25/rtl/pll.sv
for a in "together 0 0" "apart 7000 0" "late 3000 1"; do
	# shellcheck disable=SC2086
	set -- $a; run "$1" $P "$2" "$3"; echo "$1: $(grep -m3 '^PASS\|^FAIL' "$O/$1.log")"; grep -q '^PASS' "$O/$1.log" || fail=1
done
fault() { sed -E "$2" $P > "$O/f.sv"; cmp -s $P "$O/f.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run f "$O/f.sv" 3000 1; if grep -q '^PASS' "$O/f.log"; then echo "FAIL fault $1 was not seen"; fail=1; else echo "ok   fault $1: $(grep -m1 '^FAIL' "$O/f.log")"; fi; }
fault nopark  's/PARK: if \(!s_park\[1\]\) cnt <= 13.d0;/PARK: if (1'"'"'b0) cnt <= 13'"'"'d0;/'
fault nolock  's/s_lc\[1\] : s_la/1'"'"'b1 : s_la/'
fault early   's/START_N = 5000/START_N = 500/'
fault nostep  's/else s60 <= go\[1\];/else away <= 1'"'"'b1;/'
fault hvio    's/refclk\(refclk_u\)/refclk(refclk)/'
fault swap    's/in_sd \(\.inclk0x\(b\[2\]\)/in_sd (.inclk0x(b[0])/'
[ $fail = 0 ] && echo "irem_clksw: PASS" || { echo "irem_clksw: FAIL"; exit 1; }
