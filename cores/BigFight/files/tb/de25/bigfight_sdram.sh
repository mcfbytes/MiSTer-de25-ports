#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/bigfight_sdram_ctrl.sv in its DE25 form against two strict chips, in lockstep with its DE10 text (bigfight_sdram_tb.sv);
# sweeps of the SDRAM clock's phase and of the sampling clock's, at two sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/bigfight_sdram.sh [REQUESTS]   (default 100000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=${DE25_TB_OUT:-tb/out/de25}/bigfight_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/bigfight_sdram_ctrl.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/bigfight_sdram_ctrl.sv
sed -E 's/^module sdram\b/module sdram_de10/' "$O/de10.p" > "$O/de10.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pbigfight_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s bigfight_sdram_tb -o "$O/$n.vvp" tb/de25/bigfight_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/bigfight_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL bigfight_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
# de25/core_mhz: the clock pin's phase and the sampling clock's
set -- $(grep -v '^#' de25/core_mhz | grep -o '@[0-9]*ps' | tr -d '@ps')
[ $# = 2 ] || { echo "FAIL bigfight_sdram: de25/core_mhz has not two phases"; exit 1; }
PH=$1 PC=$2
# pad delays: fast corner and slow corner (de25/NOTES.md, "Phase")
SETS="200:0 4200:1100"
for r in $SETS; do
	run "r${r%:*}" "$O/de25.sv" N="$N" SEED="${r%:*}" PH="$PH" PC="$PC" R="${r%:*}" CO="${r#*:}"
	cat "$O/r${r%:*}.log"; grep -q '^PASS' "$O/r${r%:*}.log" || fail=1
done
sweep() {   # WHAT PARAMETER OTHER THE-BUILD'S
	for r in $SETS; do
		w=
		for ph in $(seq 0 19); do
			run sw "$O/de25.sv" N=1200 M=16384 "$2=$((ph * 1000))" "$3" R="${r%:*}" CO="${r#*:}"
			if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
		done
		echo "sweep of $1, clock out + data in ${r%:*} ps, command skew ${r#*:} ps, phases that pass (ns):$w"
		case "$w " in *" $(($4 / 1000)) "*) ;; *) echo "FAIL bigfight_sdram: the build's phase is outside"; fail=1 ;; esac
		[ "$(echo "$w" | wc -w)" -lt 20 ] || { echo "FAIL bigfight_sdram: the sweep has no edge"; fail=1; }
	done
}
sweep "the SDRAM clock" PH PC="$PC" "$PH"
sweep "the sampling clock" PC PH="$PH" "$PC"
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=6000 M=16384 PH="$PH" PC="$PC"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late  "the pads sampled a clock late"  's/^reg \[15:0\] dq_reg;/reg [15:0] dq_reg, late;/; s/dq_reg <= SDRAM_DQ;/begin late <= SDRAM_DQ; dq_reg <= late; end/'
fault init  "two refreshes at the start"     "s/su_t <= 7'd64/su_t <= 7'd16/"
fault wait  "a start after 100 us"           "s/sdram_startup_cycles= 14'd10240/sdram_startup_cycles= 14'd5100/"
fault refi  "a refresh every 8.2 us"         "s/cycles_per_refresh  = 14'd380/cycles_per_refresh  = 14'd410/"
fault cl    "CL3 in the mode register"       "s/^(localparam CAS_LATENCY +=) 3'd2/\1 3'd3/"
fault ap    "no auto precharge"              "s/2'b00, 1'b1, ch3_addr/2'b00, 1'b0, ch3_addr/"
fault oe    "the data bus never released"    "s/dq_oe  <= 1'b0;/dq_oe  <= dq_oe;/"
fault data  "the word of the request before" "s/dq_out <= saved_data;/if (state == STATE_IDLE) dq_out <= saved_data;/"
fault trp   "no rest after a write"          "s/^( +)state <= STATE_IDLE_4;/\1state <= STATE_IDLE;/"
fault chip1 "the second chip not started"    "s/14'd96\) chip <= 1;/14'd96) chip <= 0;/"
[ $fail = 0 ] && echo "bigfight_sdram: PASS" || { echo "bigfight_sdram: FAIL"; exit 1; }
