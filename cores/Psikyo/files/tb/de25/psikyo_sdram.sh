#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/memory/sdram/sdram.sv in its DE25 form against a strict chip model, in lockstep with its DE10 text (psikyo_sdram_tb.sv), at the
# pad delays that finished fits on this board show; a sweep of the SDRAM clock's phase; then planted faults that must each fail.
# usage: tb/de25/psikyo_sdram.sh [REQUESTS]   (default 20000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/psikyo_sdram
mkdir -p "$O"
S=rtl/memory/sdram/sdram.sv
# Icarus gives a localparam without a range the width of the sum with its carry, 5 bits here; the language says 4
wide() { sed -E 's/^localparam (STATE_[A-Z0-9]+ )/localparam [3:0] \1/' "$1"; }
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.p" $S; wide "$O/de25.p" > "$O/de25.sv"
iverilog -E -g2012 -o "$O/de10.e" $S; wide "$O/de10.e" > "$O/de10.p"
[ "$(grep -c '^localparam \[3:0\] STATE' "$O/de10.p")" = 8 ] || { echo "FAIL psikyo_sdram: the states"; exit 1; }
# the DE10 copy: the DE25's start-up length and refresh interval, so that the two can run in step
sed -E 's/^module sdram\b/module sdram_de10/; s/rfs_cnt == 670/rfs_cnt == 655/; s/reg \[4:0\] reset=5.h1f;/reg [10:0] reset = 11'"'"'d1812;/; s/reset <= 5.h1f;/reset <= 11'"'"'d1812;/; s/reg \[1:0\] mode;/reg [1:0] mode = MODE_RESET;/; s/^reg         dq_oe;/reg         dq_oe = 0;/' "$O/de10.p" > "$O/de10.sv"
[ "$(diff "$O/de10.p" "$O/de10.sv" | grep -c '^>')" = 6 ] || { echo "FAIL psikyo_sdram: the DE10 copy"; exit 1; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Ppsikyo_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s psikyo_sdram_tb -o "$O/$n.vvp" tb/de25/psikyo_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/psikyo_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL psikyo_sdram: $n does not compile"; exit 1; }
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
	for ph in $(seq 0 11); do for h in 0 500; do
		run sw "$O/de25.sv" N=600 PH=$((ph * 1000 + h)) DC="$dc" DI="$di" CS="$cs"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $((ph * 1000 + h))"; fi
	done; done
	echo "sweep, DC $dc DI $di CS $cs ps, phases that pass (ps):$w"
	case "$w " in *" 2000 "*) echo "FAIL psikyo_sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
# the control: the unchanged text passes with the parameters the faults run with
run control "$O/de25.sv" N=3000 PH="$PH"; grep -q '^PASS' "$O/control.log" || { echo "FAIL psikyo_sdram: the control of the faults"; fail=1; }
fault() {   # NAME WHAT SED [PARAMS]
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	# shellcheck disable=SC2086
	run "$1" "$O/$1.sv" N=3000 PH="$PH" ${4:-}
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault late "the pads sampled half a clock late" 's/dq_in <= SDRAM_DQ;/dq_in <= #9000 SDRAM_DQ;/'
fault ref  "no refreshes at the start"    's/if\(init_ref\) /if(0) /'
fault ap   "writes with auto precharge"   "s/!we, 1'b0, a/1'b1, 1'b0, a/"
fault pre  "PRECHARGE before tRAS"        "s/STATE_CONT \+ 4'd2;/STATE_CONT + 4'd1;/"
fault trcd "ACTIVE to READ in 1 clock"    's/RASCAS_DELAY   = 3.d2/RASCAS_DELAY   = 3'"'"'d1/'
fault refi "a refresh every 9.3 us"       's/rfs_cnt == 655\)/rfs_cnt == 800)/; s/rfs_cnt == 335\)/rfs_cnt == 790)/'
fault lane "a word taken a clock late"    's/STATE_READ2 \&\& ram_req != 0/STATE_READ3 \&\& ram_req != 0/'
fault hold "the last word not kept"       's/if \(last_word\) dout_r/if (0) dout_r/'
fault up   "start-up in 150 us"           "s/11'd1812/11'd1300/g"
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
fault keep "the bus let go with the WRITE" 's/dq_keep <= active .*;/dq_keep <= 0;/' "PH=9900 DC=1300 DI=300"
run kept "$O/de25.sv" N=3000 PH=9900 DC=1300 DI=300
if ! grep -q '^CHIP released' "$O/keep.log" || grep -q '^CHIP released' "$O/kept.log"; then echo "FAIL fault keep was not seen as a release"; fail=1; fi
[ $fail = 0 ] && echo "psikyo_sdram: PASS" || { echo "psikyo_sdram: FAIL"; exit 1; }
