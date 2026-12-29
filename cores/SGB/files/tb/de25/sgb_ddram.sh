#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Savestates and MSU-1 data on a slow DDR port (sgb_ddram_tb.sv): saves, loads and streams with every 40th access as long
# as the longest wait seen on this board; then the DE10's ddram.sv, which must fail there, and planted faults.
# usage: tb/de25/sgb_ddram.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sgb_ddram
command -v verilator >/dev/null 2>&1 || { echo "tb/de25/sgb_ddram.sh: needs Verilator" >&2; exit 2; }
mkdir -p "$O"; O=$(cd "$O" && pwd)
build() { # NAME DDRAM_FILE DEFINES...
	n=$1 f=$2; shift 2
	verilator --binary --timing -DMISTER_DE25 "$@" --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD \
		--timescale 1ps/1ps --top-module sgb_ddram_tb --Mdir "$O/$n" -o sim tb/de25/sgb_ddram_tb.sv rtl/savestates.sv rtl/savestates_regs.sv \
		rtl/savestates_gb.sv rtl/chip/MSU1/msu_data_store.sv de25/rtl/sgb_ram_a5.sv "$f" > "$O/$n.build" 2>&1 || { grep -A3 '%Error' "$O/$n.build" | head -n 20; return 1; }
}
sim() { n=$1; shift; "$O/$n/sim" "$@" > "$O/$n.log" 2>&1 || :; grep -q '^PASS' "$O/$n.log"; }
say() { grep -m1 '^long\|^FAIL' "$O/$1.log" || echo "no result"; }
S=de25/rtl/ddram_a5.sv; fails=0; nf=0
build good $S || { echo "FAILED: sgb_ddram does not build"; exit 1; }
for a in "457 40" "3400 40" "28500 40" "28500 14" "60000 40"; do
	if sim good +long=${a% *} +longn=${a#* }; then echo "ok   $(say good)"; else echo "FAIL $(say good)"; fails=$((fails + 1)); fi
done
build de10 rtl/ddram.sv -DDE10_DDRAM || { echo "FAILED: the DE10's ddram.sv does not build"; exit 1; }
if sim de10 +long=457; then echo "ok   the DE10's text without long waits: $(say de10)"; else echo "FAIL the DE10's text without long waits: $(say de10)"; fails=$((fails + 1)); fi
if sim de10 +long=28500; then echo "FAIL the DE10's text passes with long waits"; fails=$((fails + 1)); else echo "ok   the DE10's text fails: $(say de10)"; fi
while IFS='|' read -r name expr; do
	nf=$((nf + 1)); sed "$expr" $S > "$O/f_$name.sv"
	! cmp -s $S "$O/f_$name.sv" || { echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; }
	build "f_$name" "$O/f_$name.sv" || { echo "FAIL fault $name: does not build"; fails=$((fails + 1)); continue; }
	if sim "f_$name" +long=28500; then echo "FAIL fault $name: not caught"; fails=$((fails + 1)); else echo "ok   fault $name: caught ($(say "f_$name"))"; fi
done <<'F'
no_prime|s/PRIME(1'b1)/PRIME(1'b0)/
no_drop|s/drop <= 1'b1; /drop <= 1'b0; /
no_inval|s/\.inval(q_push)/.inval(1'b0)/;s/act \& (pa == nxt)/act \& (pa == nxt || pa == nxt - 29'd1)/
short_wq|s/w_pend \& ~qn\[4\]/w_pend \& (qn == 5'd0) \& slot/
F
[ $fails -eq 0 ] && echo "PASSED: sgb_ddram, $nf planted faults caught" || { echo "FAILED: sgb_ddram ($fails)"; exit 1; }
