#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The game chip's DE25 text against upstream's, in lockstep: every output on every 48 MHz clock, over all seven games,
# with the paddles, serve and sound input wired as AY-3-8500.sv wires them (tb/de25/ay_chip_tb.sv). It also measures the
# frame: 262 lines of 3072 clocks. Runs with one gate changed must fail; they stop at the tenth difference.
# Upstream's text reads names above their declaration, which Icarus 14 refuses: the lockstep build allows it, and the
# DE25 text is first compiled alone without that allowance.
# usage: tb/de25/ay_chip.sh [BASE]   (a commit, default 2588235, or a file with its rtl/ay38500NTSC.v; needs Icarus
#        Verilog >= 12, and Verilator)
# env:   DE25_TB_OUT (default tb/out/de25), AY_GAMES (first and last game of the good run, default "0 6"), AY_RUN (good,
#        bad or both; default both), AY_SIM (verilator, the default, or iverilog, which is far slower but knows X),
#        AY_FRAMES (frames a game, at least 3; default 1200, with iverilog 3: too short for the ball to appear)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ay_chip
SIM=${AY_SIM:-verilator}
case $SIM in verilator) F=${AY_FRAMES:-1200};; iverilog) F=${AY_FRAMES:-3};; *) echo "ay_chip.sh: AY_SIM?" >&2; exit 2;; esac
command -v "$SIM" >/dev/null || { echo "ay_chip.sh: needs $SIM" >&2; exit 2; }
command -v iverilog >/dev/null || { echo "ay_chip.sh: needs iverilog" >&2; exit 2; }
mkdir -p "$O"
B=${1:-2588235}
if [ -f "$B" ]; then cat "$B"; else git show "$B:rtl/ay38500NTSC.v"; fi | sed -e 's/^module ay38500NTSC(/module ay38500NTSC_ref(/' \
	-e '/^`default_nettype/d' > "$O/ref.v"
grep -q '^module ay38500NTSC_ref(' "$O/ref.v" || { echo "FAIL ay_chip: the base's module was not found"; exit 1; }
# the planted fault: the horizontal sync flop clears at count 49 of the line, not 60, so syncH differs on the first line
sed 's/`AY_NET or63 = ripple_ctr9_2 | !counter2_2060;/`AY_NET or63 = ripple_ctr9_2 | !counter2_2049;/' rtl/ay38500NTSC.v > "$O/bad.v"
# the second one: bit 3 of a score reads bit 2, which shows from the fourth point on; tennis reaches 11 on this side
sed 's/`AY_NET ripple_ctr0_5 = !ripple_ctr0\[3:3\];/`AY_NET ripple_ctr0_5 = !ripple_ctr0[2:2];/' rtl/ay38500NTSC.v > "$O/bad_score.v"
for f in bad bad_score; do
	! cmp -s rtl/ay38500NTSC.v "$O/$f.v" || { echo "FAIL ay_chip: the planted fault $f no longer applies"; exit 1; }
done
printf 'module probe; endmodule\n' > "$O/probe.v"
RELAX=
if iverilog -g2012 -gno-strict-declaration -Wno-declaration-after-use -t null "$O/probe.v" >/dev/null 2>&1; then
	RELAX="-gno-strict-declaration -Wno-declaration-after-use"
fi
iverilog -g2012 -DMISTER_DE25 -s ay38500NTSC -t null rtl/ay38500NTSC.v ||
	{ echo "FAIL ay_chip: the DE25 text does not compile by itself"; exit 1; }
# run NAME FILE FIRST LAST: games FIRST to LAST of the bench, on FILE's chip
run() {
	if [ $SIM = verilator ]; then
		verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN -DMISTER_DE25 -GFRAMES="$F" -GFIRST="$3" -GLAST="$4" \
			--top-module ay_chip_tb --Mdir "$O/v_$1" -j 4 tb/de25/ay_chip_tb.sv "$O/ref.v" "$2" > "$O/$1.build.log" 2>&1 ||
			{ echo "FAIL ay_chip: $1 does not compile"; tail -20 "$O/$1.build.log"; exit 1; }
		"$O/v_$1/Vay_chip_tb" > "$O/$1.log" 2>&1 || true
	else
		# shellcheck disable=SC2086
		iverilog -g2012 $RELAX -DMISTER_DE25 -Pay_chip_tb.FRAMES="$F" -Pay_chip_tb.FIRST="$3" -Pay_chip_tb.LAST="$4" \
			-s ay_chip_tb -o "$O/$1.vvp" tb/de25/ay_chip_tb.sv "$O/ref.v" "$2" || { echo "FAIL ay_chip: $1 does not compile"; exit 1; }
		vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
	fi
}
W=${AY_RUN:-both}
case $W in good|bad|both) ;; *) echo "ay_chip.sh: AY_RUN is good, bad or both" >&2; exit 2;; esac
G=${AY_GAMES:-0 6}
case $G in [0-6]\ [0-6]) ;; *) echo "ay_chip.sh: AY_GAMES is two game numbers, 0 to 6" >&2; exit 2;; esac
[ "${G% *}" -le "${G#* }" ] || { echo "ay_chip.sh: AY_GAMES: the first game is above the last" >&2; exit 2; }
if [ "$W" != bad ]; then
	run good rtl/ay38500NTSC.v "${G% *}" "${G#* }"
	cat "$O/good.log"
	grep -q '^PASS ay_chip' "$O/good.log" || { echo "ay_chip: FAILED"; exit 1; }
	echo "ay_chip: games $G PASSED"
fi
if [ "$W" != good ]; then
	run bad "$O/bad.v" 0 0
	grep -q '^FAIL ay_chip: 10 differences' "$O/bad.log" || { echo "FAIL ay_chip: the planted fault was not seen"; exit 1; }
	echo "ay_chip: the planted fault is seen"
	if [ $SIM = verilator ]; then
		run bad_score "$O/bad_score.v" 0 0
		grep -q '^FAIL ay_chip: 10 differences' "$O/bad_score.log" || { echo "FAIL ay_chip: the planted score fault was not seen"; exit 1; }
		echo "ay_chip: the planted score fault is seen: $(grep -m1 'upstream' "$O/bad_score.log")"
	fi
fi
