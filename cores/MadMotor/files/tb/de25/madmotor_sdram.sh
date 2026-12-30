#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's SDRAM controller at 60 MHz against a strict model of the board's chip (madmotor_sdram_tb.sv): a long run, pads, phases, planted faults.
# usage: tb/de25/madmotor_sdram.sh [run|pads|phase|faults]...   default: all. Needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -u
cd "$(dirname "$0")/../.." || exit 1
out=${DE25_TB_OUT:-tb/out/de25}/madmotor_sdram; mkdir -p "$out"
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz | awk '{print $1/1000}')
bad=0 Q=donors/Arcade-Deco16_Mister/rtl/jtframe/sdram
S=rtl/memory/jtframe_sdram64.v M=rtl/madmotor_sdram.sv B=$Q/jtframe_sdram64_bank.v CHIP=tb/de25/madmotor_sdram_strict.v
one() {   # NAME PHASE-NS CAPTURE-CLOCK PAD-OUT PAD-IN US [defines]
	name=$1 ph=$2 cap=$3 ck=$4 in=$5 us=$6; shift 6
	iverilog -g2012 -s test -o "$out/$name.vvp" -DMISTER_DE25 -DPH_NS="$ph" -DCLK_DQ="$cap" -DTPAD_CK="$ck" -DTPAD_IN="$in" -DRUN_US="$us" "$@" \
		tb/de25/madmotor_sdram_tb.sv "$CHIP" "$M" "$S" "$B" $Q/jtframe_sdram64_init.v $Q/jtframe_sdram64_latch.v $Q/jtframe_sdram64_rfsh.v > "$out/$name.log" 2>&1 &&
	vvp -n "$out/$name.vvp" >> "$out/$name.log" 2>&1
	grep -q '^PASS' "$out/$name.log"
}
want() {   # PASS|FAIL WHAT then one's arguments
	w=$1 t=$2; shift 2
	if one "$@"; then r=PASS; else r=FAIL; fi
	grep -q '^chip\|waits for ever' "$out/$1.log" || r="did not run"
	if [ "$r" = "$w" ]; then echo "ok   $t: $r"; else echo "BAD  $t: $r, expected $w"; bad=1; fi
	grep -h '^chip' "$out/$1.log" | sed 's/^/       /'
	[ "$r" = "$w" ] || grep -h '^  \|rror\|^FAIL' "$out/$1.log" | head -8
}
run() { want PASS "60 MHz, $PH ns, 5 ns round trip" run "$PH" clk_ph 3 2 6000; }
pads() {
	good=""
	for d in 0.2 1 2 3 3.9 5 6 7 7.4 7.8 8.4 8.6 9.1 10; do
		in=$(awk "BEGIN{print $d/2}")
		one pad "$PH" clk_ph "$in" "$in" 1200 && good="$good $d"
		grep -q '^chip' "$out/pad.log" || { echo "BAD  round trip $d did not run"; bad=1; }
	done
	echo "pads: clean with a round trip of$good ns"
	case "$good " in *" 5 6 7 "*) ;; *) echo "BAD  5 to 7 ns are not clean"; bad=1;; esac
}
phase() {   # the SDRAM clock's phase at every whole ns and ours, at three round trips
	for d in 0.2 4.2 6.5; do
		good="" wrong="" in=$(awk "BEGIN{print $d/2}")
		for p in 0 1 2 3 4 5 6 7 8 "$PH" 9 10 11 12 13 14 15 16; do
			if one ph "$p" clk_ph "$in" "$in" 1200; then good="$good $p"; else wrong="$wrong $p"; fi
			grep -q '^chip' "$out/ph.log" || { echo "BAD  phase $p ns did not run"; bad=1; }
		done
		echo "phase, round trip $d ns: clean at$good ns; not at${wrong:- none}"
		case "$good " in *" $PH "*) ;; *) echo "BAD  $PH ns is not clean"; bad=1;; esac
		case "$wrong " in " 0 "*) ;; *) echo "BAD  phase 0 was not refused"; bad=1;; esac
	done
}
faults() {
	want PASS "no fault" f0 "$PH" clk_ph 3 2 1200
	want FAIL "fault: SDRAM clock in phase" f1 0 clk_ph 3 2 1200
	T=$S
	sed 's/dq_oe  <= wr_cycle;/dq_oe  <= 1;/' "$T" > "$out/f_oe.v"
	sed "s/{sdram_dqmh, sdram_dqml} = MISTER ? sdram_a\[12:11\] : dqm/{sdram_dqmh, sdram_dqml} = 2'b11/" "$T" > "$out/f_dqm.v"
	sed 's/integer HF=(SYS_HZ>48000000)/integer HF=0/' "$M" > "$out/f_hf.sv"
	sed 's/refresh<=refresh_count==/refresh<=0\&\&refresh_count==/' "$M" > "$out/f_ref.sv"
	sed 's/\*3)\/400000/*3)\/250000/' "$M" > "$out/f_slow.sv"
	for f in f_oe.v f_dqm.v; do cmp -s "$out/$f" "$T" && { echo "BAD  $f changed nothing"; bad=1; }; done
	S=$out/f_oe.v;  want FAIL "fault: DQ always driven" f2 "$PH" clk_ph 3 2 1200
	S=$out/f_dqm.v; want FAIL "fault: byte masks always on" f3 "$PH" clk_ph 3 2 1200
	S=$T; T=$M
	for f in f_hf.sv f_ref.sv f_slow.sv; do cmp -s "$out/$f" "$T" && { echo "BAD  $f changed nothing"; bad=1; }; done
	M=$out/f_hf.sv;   want FAIL "fault: one clock for tRCD and tRP (the 48 MHz form)" f4 "$PH" clk_ph 3 2 1200
	M=$out/f_ref.sv;  want FAIL "fault: no refresh" f5 "$PH" clk_ph 3 2 1200
	M=$out/f_slow.sv; want FAIL "fault: a refresh each 12 us" f6 "$PH" clk_ph 3 2 8000
	M=$T; T=$CHIP
	sed 's/tRCD=18.0/tRCD=34.0/' "$T" > "$out/f_chip.v"; cmp -s "$out/f_chip.v" "$T" && bad=1
	CHIP=$out/f_chip.v; want FAIL "fault: a chip with tRCD 34 ns" f7 "$PH" clk_ph 3 2 1200
	CHIP=$T
	# upstream's bank: does the overdue refresh lose or hold a read here? For the record, either way
	sed 's/`ifdef MISTER_DE25/`ifdef NOT_THIS/' "$B" > "$out/f_help.v"; K=$B; B=$out/f_help.v
	if one f8 "$PH" clk_ph 3 2 6000; then echo "note upstream's bank without the repair passes too"; else echo "note upstream's bank without the repair fails:"; fi; grep -h '^chip\|^FAIL' "$out/f8.log" | sed 's/^/       /'; B=$K
}
[ $# -gt 0 ] || set -- run pads phase faults
for a in "$@"; do "$a"; done
[ $bad = 0 ] && echo "madmotor_sdram: PASS" || { echo "madmotor_sdram: FAIL"; exit 1; }
