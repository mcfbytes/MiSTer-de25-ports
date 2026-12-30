#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's SDRAM controller at its 48 MHz against a strict model of the board's chip (tumble_sdram_tb.v): a long run, pads, phases, planted faults.
# usage: tb/de25/tumble_sdram.sh [run|pads|phase|faults]...   default: all. Needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -u
cd "$(dirname "$0")/../.." || exit 1
out=${DE25_TB_OUT:-tb/out/de25}/tumble_sdram; mkdir -p "$out"
here=tb/de25 hdl=rtl/jtframe
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz | awk '{print $1/1000}')
case $PH in *.*) ;; *) echo "FAIL no phase in de25/core_mhz"; exit 1;; esac
bad=0
S=$hdl/sdram/jtframe_sdram64.v
RF=$hdl/sdram/jtframe_sdram64_rfsh.v
CHIP=$here/tumble_sdram_strict.v

# one <name> <SDRAM clock's phase, ns> <capture clock> <pad out> <pad in> <us> [defines]
one() {
	name=$1 ph=$2 cap=$3 ck=$4 in=$5 us=$6; shift 6
	iverilog -g2012 -s test -o "$out/$name.vvp" -DMISTER_DE25 -DJTFRAME_MCLK=48000000 -DJTFRAME_SHIFT=1 -DJTFRAME_180SHIFT=0 \
		-DLEN0=32 -DLEN1=32 -DLEN2=32 -DLEN3=32 \
		-DPER_NS=20.8333 -DPH_NS="$ph" -DCLK_DQ="$cap" -DTPAD_CK="$ck" -DTPAD_IN="$in" -DRUN_US="$us" "$@" \
		"$here/tumble_sdram_tb.v" "$CHIP" "$hdl/jtframe_board_sdram.v" "$S" "$RF" "$hdl/clocking/jtframe_frac_cen.v" \
		"$hdl"/sdram/jtframe_sdram64_bank.v "$hdl"/sdram/jtframe_sdram64_init.v "$hdl"/sdram/jtframe_sdram64_latch.v \
		"de25/rtl/jtframe_de25_dual_ram.v" > "$out/$name.log" 2>&1 &&
	vvp -n "$out/$name.vvp" >> "$out/$name.log" 2>&1
	grep -q '^PASS' "$out/$name.log"
}
want() {   # want <PASS|FAIL> <what> then one's arguments
	w=$1 t=$2; shift 2
	if one "$@"; then r=PASS; else r=FAIL; fi
	grep -q '^chip' "$out/$1.log" || r="did not run"
	if [ "$r" = "$w" ]; then echo "ok   $t: $r"; else echo "BAD  $t: $r, expected $w"; bad=1; fi
	grep -h '^checked\|^chip\|^load' "$out/$1.log" | sed 's/^/       /'
	[ "$r" = "$w" ] || grep -h '^  \|rror' "$out/$1.log" | head -8
}

run() { want PASS "48 MHz, $PH ns, 5 ns round trip" run "$PH" clk_ph 3 2 4000; }

pads() {   # which pad delays (clock out and data in) each way of taking the data allows
	for c in "clk_ph the SDRAM clock (this port)" "clk the controller's clock (upstream)"; do
		good=""
		for d in 0.2 1 2 3 3.9 5 6 7 7.4 7.8 8.4 9.1 10 11 12 12.6 13.2; do
			in=$(awk "BEGIN{print $d/2}")
			if one "pad" "$PH" "${c%% *}" "$in" "$in" 200; then good="$good $d"; fi
		done
		echo "pads, data taken on ${c#* }: clean with a round trip of$good ns"
		[ -n "$good" ] || bad=1
	done
}

phase() {   # the SDRAM clock's phase at every whole ns, upstream's 5208 ps and ours, at the board's least, middle and longest round trip
	for d in 3.9 6.5 9.1; do
		good="" wrong="" in=$(awk "BEGIN{print $d/2}")
		for p in 0 1 2 3 4 5 5.208 5.555 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
			if one ph "$p" clk_ph "$in" "$in" 200; then good="$good $p"; else wrong="$wrong $p"; fi
			grep -q '^chip' "$out/ph.log" || { echo "BAD  phase $p ns did not run"; bad=1; }
		done
		echo "phase, round trip $d ns: clean at$good ns; not at${wrong:- none}"
		case "$good " in *" 5.555 "*) ;; *) echo "BAD  5.555 ns is not clean"; bad=1;; esac
		case "$wrong " in " 0 "*) ;; *) echo "BAD  phase 0 was not refused"; bad=1;; esac
	done
}

faults() {   # the model must see each planted fault
	want PASS "no fault" f0 "$PH" clk_ph 3 2 200
	want FAIL "fault: SDRAM clock in phase" f1 0 clk_ph 3 2 200
	T=$S
	sed 's/dq_oe  <= wr_cycle;/dq_oe  <= 1;/' "$T" > "$out/f_oe.v"
	sed "s/{sdram_dqmh, sdram_dqml} = MISTER ? sdram_a\[12:11\] : dqm/{sdram_dqmh, sdram_dqml} = 2'b00/" "$T" > "$out/f_dqm.v"
	sed 's/pre_br & !rfshing & !rfsh_bg;/pre_br \& !rfshing;/; s/if( rfshing || rfsh_bg ) begin/if( rfshing ) begin/' "$T" > "$out/f_win.v"
	sed 's/\.start      ( rfsh      )/.start(1'"'b0"')/' "$T" > "$out/f_ref.v"
	for f in f_oe f_dqm f_win f_ref; do cmp -s "$out/$f.v" "$T" && { echo "BAD  $f changed nothing"; bad=1; }; done
	S=$out/f_oe.v;  want FAIL "fault: DQ always driven" f2 "$PH" clk_ph 3 2 200
	S=$out/f_dqm.v; want FAIL "fault: byte masks lost" f3 "$PH" clk_ph 3 2 200
	S=$out/f_win.v; want FAIL "fault: a loader's write in the clock of a forced refresh" f4 "$PH" clk_ph 3 2 200
	S=$out/f_ref.v; want FAIL "fault: the refresh never starts" f7 "$PH" clk_ph 3 2 2000
	S=$T; T=$CHIP
	sed 's/tRP=18.0/tRP=21.0/' "$T" > "$out/f_chip.v"
	sed 's/tRFC=80.0/tRFC=84.0/' "$T" > "$out/f_rfc.v"
	CHIP=$out/f_chip.v; want FAIL "fault: a chip with tRP 21 ns" f5 "$PH" clk_ph 3 2 200
	CHIP=$out/f_rfc.v;  want FAIL "fault: a chip with tRFC 84 ns" f6 "$PH" clk_ph 3 2 2000
	CHIP=$T
}

[ $# -gt 0 ] || set -- run pads phase faults
for a in "$@"; do "$a"; done
[ $bad = 0 ] && echo "tumble_sdram: PASS" || { echo "tumble_sdram: FAIL"; exit 1; }
