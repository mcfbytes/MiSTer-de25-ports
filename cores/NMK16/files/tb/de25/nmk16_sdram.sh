#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form against a strict chip model, in lockstep with its DE10 text (nmk16_sdram_tb.sv), at the
# pad delays that finished fits on this board show; a sweep of the SDRAM clock's phase; then planted faults that must each fail.
# usage: tb/de25/nmk16_sdram.sh [REQUESTS]   (default 20000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/nmk16_sdram
mkdir -p "$O"
S=rtl/sdram.sv
# Icarus gives a localparam without a range the width of the sum with its carry, 5 bits here; the language says 4
# and the refresh counter starts at 0, as in the device
wide() { sed -E 's/^localparam (STATE_[A-Z0-9]+ )/localparam [3:0] \1/; s/^\treg \[9:0\] rfs_cnt;/\tstatic reg [9:0] rfs_cnt = 0;/; s/^\treg rfs, rfs2;/\tstatic reg rfs = 0, rfs2 = 0;/' "$1"; }
iverilog -E -g2012 -DMISTER_DE25 -DSIMULATION -o "$O/de25.p" $S; wide "$O/de25.p" > "$O/de25.sv"
iverilog -E -g2012 -DSIMULATION -o "$O/de10.e" $S; wide "$O/de10.e" > "$O/de10.p"
[ "$(grep -c "static reg" "$O/de10.p")$(grep -c "static reg" "$O/de25.sv")" = 22 ] || { echo "FAIL nmk16_sdram: the refresh counter"; exit 1; }
[ "$(grep -c '^localparam \[3:0\] STATE' "$O/de10.p")" = 6 ] || { echo "FAIL nmk16_sdram: the states"; exit 1; }
sed -E 's/^module sdram$/module sdram_de10/; s/^reg        sdram_dq_oe;/reg        sdram_dq_oe = 0;/' "$O/de10.p" > "$O/de10.sv"
[ "$(diff "$O/de10.p" "$O/de10.sv" | grep -c '^>')" = 2 ] || { echo "FAIL nmk16_sdram: the DE10 copy"; exit 1; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pnmk16_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s nmk16_sdram_tb -o "$O/$n.vvp" tb/de25/nmk16_sdram_model.sv "$d" "$O/de10.sv" sys/de25/de25_sdram_clk.sv \
		tb/de25/nmk16_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL nmk16_sdram: $n does not compile"; exit 1; }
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
	case "$w " in *" 2000 "*) echo "FAIL nmk16_sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
# the control: the unchanged text passes with the parameters the faults run with
run control "$O/de25.sv" N=3000 PH="$PH"; grep -q '^PASS' "$O/control.log" || { echo "FAIL nmk16_sdram: the control of the faults"; fail=1; }
fault() {   # NAME WHAT SED [PARAMS]
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	# shellcheck disable=SC2086
	run "$1" "$O/$1.sv" N=3000 PH="$PH" ${4:-}
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault early "the pads sampled a clock early" 's/dout <= SDRAM_DQ;/dout <= dqn;/; s/^reg \[15:0\] dout;/reg [15:0] dout, dqn; always @(posedge clk) dqn <= SDRAM_DQ;/'
fault ref  "no refreshes at the start"    "s/reset >= 13'd5/reset >= 13'd99/"
fault up   "start-up in 150 us"           "s/13'd4800/13'd1800/g"
fault ap   "the second READ with auto precharge" "s/2'b00, a\[9:2\], 1'b1/2'b10, a[9:2], 1'b1/"
fault pre  "PRECHARGE before tRAS"        "s/STATE_START\+3'd6/STATE_START+3'd4/"
fault trcd "ACTIVE to READ in 1 clock"    "s/RASCAS_DELAY = 3'd2/RASCAS_DELAY = 3'd1/"
fault refi "a refresh every 9.3 us"       "s/rfs_cnt == REFRESH_CYCLES\)/rfs_cnt == 890)/; s/REFRESH_CYCLES >> 1/880/"
fault odd  "the odd word taken a clock early" "s/dout0_h <= dout;/dout0_h <= SDRAM_DQ;/"
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
fault keep "the bus let go with the WRITE" 's/dq_keep <= 1.b1;/dq_keep <= 0;/' "PH=8700 DC=1300 DI=300"
run kept "$O/de25.sv" N=3000 PH=8700 DC=1300 DI=300
if ! grep -q '^CHIP released' "$O/keep.log" || grep -q '^CHIP released' "$O/kept.log"; then echo "FAIL fault keep was not seen as a release"; fail=1; fi
[ $fail = 0 ] && echo "nmk16_sdram: PASS" || { echo "nmk16_sdram: FAIL"; exit 1; }
