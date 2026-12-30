#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# heavyunit_sdram with its controller in the DE25 form against strict models of the board's two chips, in lockstep with its DE10 text (heavyunit_sdram_tb.sv);
# a sweep of the SDRAM clock's phase at two sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/heavyunit_sdram.sh [REQUESTS]   (default 60000; 12000 takes 2 minutes)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-60000}
O=${DE25_TB_OUT:-tb/out/de25}/heavyunit_sdram
mkdir -p "$O"
F="rtl/vendor/heavyunit_sdram_controller.sv rtl/heavyunit_sdram.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" $F
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$O/de10.p" $F
sed -E 's/\bheavyunit_sdram(_controller)?\b/\0_de10/g' "$O/de10.p" | \
	sed -E '/^reg +(\[2:0\] command|chip);$/d; s/^assign SDRAM_nCS .*/reg [2:0] command; reg chip;\n&/' > "$O/de10.sv"      # Icarus wants them declared first
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pheavyunit_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s heavyunit_sdram_tb -o "$O/$n.vvp" tb/de25/heavyunit_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/heavyunit_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL heavyunit_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
# pad delays: fast corner and slow corner (de25/NOTES.md, "Phase")
SETS="200:0 4200:1100"
for r in $SETS; do
	run "r${r%:*}" "$O/de25.sv" N="$N" SEED="${r%:*}" PH="$PH" R="${r%:*}" CO="${r#*:}"
	cat "$O/r${r%:*}.log"; grep -q '^PASS' "$O/r${r%:*}.log" || fail=1
done
for r in $SETS; do
	w=
	for ph in $(seq 0 20); do
		run sw "$O/de25.sv" N=900 M=65536 PH=$((ph * 1000)) R="${r%:*}" CO="${r#*:}"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, clock out + data in ${r%:*} ps, command skew ${r#*:} ps, phases that pass (ns):$w"
	case "$w " in *" $((PH / 1000)) "*) ;; *) echo "FAIL heavyunit_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*|*" 20 "*) echo "FAIL heavyunit_sdram: the sweep has no edge"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=3000 M=65536 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late "the pads sampled a clock late" 's/^ *reg \[15:0\] dq_reg;/reg [15:0] dq_reg, late;/; s/dq_reg <= dq_in;/begin late <= dq_in; dq_reg <= late; end/'
fault init "two refreshes at the start"   "s/su_step <= 7'd65/su_step <= 7'd17/"
fault refi "a refresh every 8.2 us"       's/CLK_HZ\/128000/CLK_HZ\/122000/'
fault trfc "the second refresh of a pair at once, then two clocks" "s/state +<= STATE_IDLE_5;( *)\$/state <= STATE_IDLE_1;\1/"
fault cl   "CL2 in the mode register"     "s/CAS_LATENCY, ACCESS_TYPE/3'd2, ACCESS_TYPE/"
fault ap   "no auto precharge"            "s/\{2'b00,1'b1,ch4_addr/{2'b00,1'b0,ch4_addr/"
fault oe   "the data bus never released"  "s/^( *)dq_oe <= 1'b0;$/\1dq_oe <= dq_oe;/"
fault dq   "the write data driven a clock late" "s/^    dq_oe <= 1'b0;$/    dq_oe <= late; late <= 0;/; s/^( *)dq_oe <= 1'b1;$/\1late <= 1;/; s/^ *reg \[15:0\] dq_reg;/reg [15:0] dq_reg; reg late;/"
fault chip2 "the second chip gets no mode" "s/chip <= su_second;/chip <= 0;/"
[ $fail = 0 ] && echo "heavyunit_sdram: PASS" || { echo "heavyunit_sdram: FAIL"; exit 1; }
