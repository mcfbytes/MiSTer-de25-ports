#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# xybots_sdram in its DE25 form against a strict chip model, in lockstep with its DE10 text (xybots_sdram_tb.sv);
# a sweep of the SDRAM clock's phase at three sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/xybots_sdram.sh [REQUESTS]   (default 100000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=${DE25_TB_OUT:-tb/out/de25}/xybots_sdram
mkdir -p "$O"
F=rtl/mem/xybots_sdram.sv
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" "$F"
iverilog -E -g2012 -o "$O/de10.p" "$F"
sed -E 's/\bxybots_sdram\b/&_de10/' "$O/de10.p" > "$O/de10.sv"
# Icarus takes no enum out of a conditional: the same as an if
sed -i -E 's/state <= we_l \? S_WR : S_BURST;/if (we_l) state <= S_WR; else state <= S_BURST;/' "$O/de25.sv" "$O/de10.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pxybots_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s xybots_sdram_tb -o "$O/$n.vvp" tb/de25/xybots_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/xybots_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL xybots_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
# pad delays: fast corner, slow corner (de25/NOTES.md, "Phase"), and an older, wider guess
SETS="200:0 4200:1100 9100:0"
for r in $SETS; do
	run "r${r%:*}" "$O/de25.sv" N="$N" SEED="${r%:*}" PH="$PH" R="${r%:*}" CO="${r#*:}"
	cat "$O/r${r%:*}.log"; grep -q '^PASS' "$O/r${r%:*}.log" || fail=1
done
for r in $SETS; do
	w=
	for ph in $(seq 0 17); do
		run sw "$O/de25.sv" N=1500 PH=$((ph * 1000)) R="${r%:*}" CO="${r#*:}"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, clock out + data in ${r%:*} ps, command skew ${r#*:} ps, phases that pass (ns):$w"
	case "$w " in *" $((PH / 1000)) "*) ;; *) echo "FAIL xybots_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*) echo "FAIL xybots_sdram: the sweep has no edge"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=3000 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late "the pads sampled on the controller's clock" 's/@\(posedge clk_sdram\) dq_in/@(posedge clk) dq_in/'
fault init "two refreshes at the start"   "s/ref_init == 4'd7/ref_init == 4'd1/"
fault refi "a refresh every 8.4 us"       's/7800\*CLK_KHZ/8800*CLK_KHZ/'
fault trfc "a REFRESH of one clock"       's/ 66\*CLK_KHZ/ 20*CLK_KHZ/'
fault cl   "CL3 in the mode register"     "s/3'b010, 1'b0, 3'b000/3'b011, 1'b0, 3'b000/"
fault ap   "no auto precharge"            "s/wire +ap_last +=.*/wire ap_last = 1'b0;/"
fault oe   "the data bus never released"  's/dqoe_r <= dq_oe;/dqoe_r <= dq_oe || dqoe_r;/'
[ $fail = 0 ] && echo "xybots_sdram: PASS" || { echo "xybots_sdram: FAIL"; exit 1; }
