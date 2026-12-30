#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's memory module against a strict model of the chip: a long run, pad delays, phases, planted faults (de25/NOTES.md, SDRAM).
# usage: tb/de25/pwb351024a_sdram.sh [run|pads|phase|faults]...   default: all. Needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -u
cd "$(dirname "$0")/../.." || exit 1
O=${DE25_TB_OUT:-tb/out/de25}/pwb351024a_sdram; mkdir -p "$O"; O=$(cd "$O" && pwd)
V=rtl/framework/sdram; bad=0
C=rtl/framework/pwb_sdram_controller.v RF=$V/jtframe_sdram64_rfsh.v BANK=$V/jtframe_sdram64_bank.v CHIP=tb/de25/pwb351024a_sdram_strict.v R=rtl/framework/pwb_roms.sv
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz | awk '{print $1/1000}')
case $PH in *.*) ;; *) echo "FAIL no phase in de25/core_mhz"; exit 1;; esac
# one NAME PHASE-ns CAPTURE-CLOCK PAD-OUT PAD-IN MICROSECONDS
one() {
	iverilog -g2012 -s test -o "$O/$1.vvp" -DMISTER_DE25 -DPH_NS="$2" -DCLK_DQ="$3" -DTPAD_CK="$4" -DTPAD_IN="$5" -DRUN_US="$6" tb/de25/pwb351024a_sdram_tb.sv "$CHIP" "$R" \
		rtl/framework/pwb_download.sv "$C" rtl/framework/pwb_sdram_init.v "$RF" "$BANK" $V/jtframe_sdram64_latch.v \
		$V/jtframe_ramslot_ctrl.v $V/jtframe_rom_[123]slot*.v $V/jtframe_romrq*.v $V/jtframe_ucache.v > "$O/$1.log" 2>&1 && vvp -n "$O/$1.vvp" >> "$O/$1.log" 2>&1
	grep -q '^PASS' "$O/$1.log"
}
want() {   # want PASS|FAIL WHAT, then one's arguments
	w=$1 t=$2; shift 2
	if one "$@"; then r=PASS; else r=FAIL; fi
	grep -q '^chip' "$O/$1.log" || r="did not run"
	if [ "$r" = "$w" ]; then echo "ok   $t: $r"; else echo "BAD  $t: $r, expected $w"; bad=1; fi
	grep -h '^checked\|^chip' "$O/$1.log" | sed 's/^/       /'
	[ "$r" = "$w" ] || grep -h '^  \|rror' "$O/$1.log" | head -8
}
run() { want PASS "48 MHz, $PH ns, 5 ns round trip" run "$PH" clk_ph 3 2 4000; }
pads() {
	for c in "clk_ph the SDRAM clock (this core)" "clk the controller's clock"; do
		good=""
		for d in 0.2 1 2 3 3.9 5 6 7 7.4 7.8 8.4 9.1 10 11 12 12.6 13.2; do
			in=$(awk "BEGIN{print $d/2}")
			if one pad "$PH" "${c%% *}" "$in" "$in" 200; then good="$good $d"; fi
			grep -q '^chip' "$O/pad.log" || { echo "BAD  round trip $d did not run"; bad=1; }
		done
		echo "pads, data taken on ${c#* }: clean with a round trip of${good:- none} ns"
		case $c in clk_ph*) [ -n "$good" ] || bad=1;; esac
	done
}
phase() {
	for d in 3.9 6.5 9.1; do
		good="" wrong="" in=$(awk "BEGIN{print $d/2}")
		for p in 0 1 2 3 4 5 5.208 "$PH" 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
			if one ph "$p" clk_ph "$in" "$in" 200; then good="$good $p"; else wrong="$wrong $p"; fi
			grep -q '^chip' "$O/ph.log" || { echo "BAD  phase $p ns did not run"; bad=1; }
		done
		echo "phase, round trip $d ns: clean at$good ns; not at${wrong:- none}"
		case "$good " in *" 5.208 $PH "*) ;; *) echo "BAD  5.208 and $PH ns are not both clean"; bad=1;; esac
		case "$wrong " in " 0 "*) ;; *) echo "BAD  phase 0 was not refused"; bad=1;; esac
	done
}
# fault NAME VARIABLE FILE SED-EXPRESSION MICROSECONDS
fault() {
	f=$((f + 1)); e=${3##*.}; sed "$4" "$3" > "$O/f$f.$e"
	cmp -s "$3" "$O/f$f.$e" && { echo "BAD  fault $1 changed nothing"; bad=1; return; }
	eval "$2=\$O/f$f.$e"; want FAIL "fault: $1" "f$f" "$PH" clk_ph 3 2 "$5"; eval "$2=\$3"
}
faults() {
	f=0
	want PASS "no fault" f0 "$PH" clk_ph 3 2 200
	want FAIL "fault: SDRAM clock in phase" fp 0 clk_ph 3 2 200
	fault "one clock for tRCD and tRP" R "$R" 's/\.HF(1)/.HF(0)/' 200
	fault "a command from an idle bank while a refresh is overdue" BANK "$BANK" 's/\&\&!help);/);/;s/rd_wr \& ~help/rd_wr/' 4000
	fault "DQ always driven" C "$C" 's/sdram_oe <= wr_cycle;/sdram_oe <= 1;/' 200
	fault "byte masks lost" C "$C" "s/wr_cycle ? mask_mux : 2'd0/2'd0/" 200
	fault "the refresh never starts" C "$C" "s/\\.start      ( rfsh      )/.start(1'b0)/" 2000
	fault "a chip with tRP 42 ns" CHIP "$CHIP" 's/tRP=18.0/tRP=42.0/' 200
	fault "a chip with tRFC 230 ns" CHIP "$CHIP" 's/tRFC=80.0/tRFC=230.0/' 2000
	fault "the wrong half of the image in bank 1" R "$R" "s/u_btiles/u_btiles/;s/\\.SLOT0_DW(32),\\.SLOT0_OFFSET(22'h010000)/.SLOT0_DW(32),.SLOT0_OFFSET(22'h010002)/" 200
}
[ $# -gt 0 ] || set -- run pads phase faults
for t in "$@"; do "$t"; done
[ $bad = 0 ] && echo "pwb351024a_sdram: PASS" || { echo "pwb351024a_sdram: FAIL"; exit 1; }
