#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/pm_rt_tb.sv: the 32 kHz timers of the DE25 text and of upstream's, counted over some seconds. Needs Verilator 5.
# usage: tb/de25/pm_rt.sh [MILLISECONDS]   (default 3000)      env: DE25_TB_OUT (default tb/out/de25), PM_BASE (4c0baf3)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pm_rt; rm -rf "$O"; mkdir -p "$O"
BASE=${PM_BASE:-4c0baf3}
for m in timer timer256 rtc; do git show "$BASE:rtl/$m.sv" | sed "s/^module $m\$/module up_$m/" > "$O/up_$m.sv"; grep -q "^module up_$m" "$O/up_$m.sv"; done
sed -n '/^reg \[13:0\] rt_phase = 0;/,/^end$/p' pokemon_mini.sv > "$O/rt_phase.vh"; grep -q 'clk_rt_ce = ' "$O/rt_phase.vh"
# the DE25 text alone: with both texts in one compile the macro would reach upstream's too, which does not test it
verilator --binary --timing -j 1 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25 -I"$O" --top-module tb --Mdir "$O/obj" -o pm_rt \
	tb/de25/pm_rt_tb.sv rtl/timer.sv rtl/timer256.sv rtl/rtc.sv "$O/up_timer.sv" "$O/up_timer256.sv" "$O/up_rtc.sv" > "$O/build.log" 2>&1 ||
	{ tail -20 "$O/build.log"; echo "FAILED: pm_rt does not build"; exit 1; }
"$O/obj/pm_rt" +MS="${1:-3000}" | tee "$O/run.log" | grep -v 'finish'
grep -q '^PASSED' "$O/run.log"
