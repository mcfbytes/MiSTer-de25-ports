#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form against a strict chip model, in lockstep with its DE10 text (raiden_sdram_tb.sv);
# a sweep of the SDRAM clock's phase at three sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/raiden_sdram.sh [REQUESTS]   (default 100000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=${DE25_TB_OUT:-tb/out/de25}/raiden_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/sdram.sv
iverilog -E -g2012 -DSIMULATION -o "$O/de10.p" rtl/sdram.sv
# the DE10 text has registers that power up at 0 in the FPGA and at X here
sed -E 's/^module sdram\b/module sdram_de10/; s/^([[:space:]]*)reg \[9:0\] rfs_cnt;/\1reg [9:0] rfs_cnt = 0;/; s/^([[:space:]]*)reg rfs, rfs2;/\1reg rfs = 0, rfs2 = 0;/' "$O/de10.p" > "$O/de10.sv"
grep -q 'module sdram_de10' "$O/de10.sv" && grep -q 'rfs = 0, rfs2 = 0' "$O/de10.sv" || { echo "FAIL raiden_sdram: the DE10 copy"; exit 1; }
printf 'module de25_sdram_clk(input wire clk, output wire SDRAM_CLK); assign SDRAM_CLK = clk; endmodule\n' > "$O/sdclk.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Praiden_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s raiden_sdram_tb -o "$O/$n.vvp" tb/de25/raiden_sdram_model.sv "$d" "$O/de10.sv" "$O/sdclk.sv" \
		tb/de25/raiden_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL raiden_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
# DC:DI:CS, ps: the clock pin behind the pins, the read word's way back, the pins behind the clock pin. Fits of eleven ports on this
# board give 1.6 to 4.3 ns for clock out + data in, 0.9 ns and an estimated 1.4 ns for the rest (de25/NOTES.md); the first arm is only swept
k=0
for r in 100:100:0 100:1500:0 100:4200:1100 1400:200:0 1400:2900:0; do
	k=$((k + 1)); IFS=: read -r dc di cs <<EOT
$r
EOT
	if [ $k -gt 1 ]; then
		run "r$k" "$O/de25.sv" N="$N" SEED="$k" PH="$PH" DC="$dc" DI="$di" CS="$cs"
		grep -E 'CHIP|FAIL|PASS' "$O/r$k.log" | head; grep -q '^PASS' "$O/r$k.log" || fail=1
	fi
	w=
	for ph in $(seq 0 12); do
		run sw "$O/de25.sv" N=1500 PH=$((ph * 1000)) DC="$dc" DI="$di" CS="$cs"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, DC $dc DI $di CS $cs ps, phases that pass (ns):$w"
	case "$w " in *" 2 "*) echo "FAIL raiden_sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=3000 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late "the pads sampled half a clock late" 's/dq_in <= SDRAM_DQ;/dq_in <= #9000 SDRAM_DQ;/'
fault ref  "no refreshes at the start"    's/if\(init_ref\) /if(0) /'
fault ap   "reads with auto precharge"    "s/\{dqm, 2'b00,/{dqm, 2'b10,/"
fault pre  "PRECHARGE before tRAS"        "s/STATE_CONT \+ 4'd2;/STATE_CONT + 4'd1;/"
fault trcd "ACTIVE to READ in 1 clock"    's/RASCAS_DELAY   = 3.d2/RASCAS_DELAY   = 3'"'"'d1/'
fault refi "a refresh every 8.7 us"       's/rfs_cnt == 500\)/rfs_cnt == 700)/; s/rfs_cnt == 250\)/rfs_cnt == 690)/'
fault hold "the held word not kept"       's/if\(fresh\) dout_hold <= dq_in;/dout_hold <= dq_in;/'
sed -E 's/dq_keep <= active .*;/dq_keep <= 0;/' "$O/de25.sv" > "$O/keep.sv"; cmp -s "$O/de25.sv" "$O/keep.sv" && { echo "FAIL fault keep: changes nothing"; fail=1; }
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
run keep "$O/keep.sv" N=3000 PH=10600 DC=1400 DI=200; run kept "$O/de25.sv" N=3000 PH=10600 DC=1400 DI=200
if grep -q '^CHIP released' "$O/keep.log" && ! grep -q '^CHIP released' "$O/kept.log"; then echo "ok   fault keep (the bus let go with the WRITE): seen"
else echo "FAIL fault keep was not seen"; fail=1; fi
[ $fail = 0 ] && echo "raiden_sdram: PASS" || { echo "raiden_sdram: FAIL"; exit 1; }
