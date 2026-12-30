#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# steel_sdram_backend with steel_sdram_chip in its DE25 form against a strict chip model, in lockstep with its DE10 text (steel_sdram_tb.sv);
# a sweep of the SDRAM clock's phase at two sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/steel_sdram.sh [REQUESTS]   (default 100000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=${DE25_TB_OUT:-tb/out/de25}/steel_sdram
mkdir -p "$O"
F="rtl/steel_sdram_chip.sv rtl/steel_sdram_backend.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" $F
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$O/de10.p" $F
sed -E 's/\bsteel_sdram_(chip|backend)\b/&_de10/g' "$O/de10.p" > "$O/de10.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Psteel_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s steel_sdram_tb -o "$O/$n.vvp" tb/de25/steel_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/steel_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL steel_sdram: $n does not compile"; exit 1; }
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
		run sw "$O/de25.sv" N=1200 PH=$((ph * 1000)) R="${r%:*}" CO="${r#*:}"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, clock out + data in ${r%:*} ps, command skew ${r#*:} ps, phases that pass (ns):$w"
	case "$w " in *" $((PH / 1000)) "*) ;; *) echo "FAIL steel_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*|*" 20 "*) echo "FAIL steel_sdram: the sweep has no edge"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=3000 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late "the pads sampled a clock late" 's/^ *reg +\[15:0\] +doutReg;/reg [15:0] doutReg, late;/; s/doutReg <= io_sdram_dout;/begin late <= io_sdram_dout; doutReg <= late; end/'
fault init "two refreshes at the start"   "s/waitCounter >= INIT_REFRESH0_AT/waitCounter >= 15'h4B25/"
fault refi "a refresh every 8.2 us"       's/REFRESH_MS=56/REFRESH_MS=70/'
fault trfc "a REFRESH of two clocks"      "s/REFRESH_DONE_AT += 15'h0005/REFRESH_DONE_AT = 15'h0001/"
fault cl   "CL3 in the mode register"     "s/13'h222/13'h232/"
fault ap   "no auto precharge"            "s/\{4'h2, requestReg_addr_col\}/{4'h0, requestReg_addr_col}/"
fault oe   "the data bus never released"  's/oeNReg <= nextCommand != COMMAND_WRITE;/oeNReg <= (nextCommand != COMMAND_WRITE) \&\& oeNReg;/'
fault chip1 "a deselect that the second chip takes as a command" "s/COMMAND_DESELECT += 4'hF/COMMAND_DESELECT = 4'h8/"
[ $fail = 0 ] && echo "steel_sdram: PASS" || { echo "steel_sdram: FAIL"; exit 1; }
