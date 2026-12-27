#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# altair_emu_tb.sv: the whole core with its panel, from the keyboard to the LEDs and the terminal, with programs of our own
# (altair_prog.py; the TurnMon ROM's bytes are replaced in a copy).
# With F, planted faults, each of which must give a BAD line: cen (ON/OFF not on the machine's enable), turnmon (the menu's
# line lost, as upstream's), clk (the panel's switches never reach the machine), out (the LEDs' word cut).
# usage: tb/de25/altair_emu.sh [F]   (Verilator 5; minutes)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
P=${DE25_TB_OUT:-tb/out/de25}/altair_emu; mkdir -p "$P"; P=$(cd "$P" && pwd)
run() { # NAME [FILE SED]
	O=$P/$1; mkdir -p "$O/rtl" "$O/p"
	cp Altair8800.sv sys/video_cleaner.sv rtl/core/*.v rtl/core/altair.sv rtl/display/cursor.v rtl/display/d_flip_flop.v rtl/display/delay.v rtl/display/*.sv \
		rtl/roms/altair/turnmon_mem.v rtl/roms/altair/samples_mem_bin_io.sv de25/rtl/*.sv "$O/rtl/"
	rm -f "$O/rtl/common.sv" "$O/rtl/clk_divn.v" "$O/rtl/rom_memory.v"
	python3 -B -I tb/de25/altair_prog.py "$O/p" 1 "$O/rtl/turnmon_mem.v" > "$O/setup.log"
	python3 -B -I tb/de25/altair_upstream.py "$O" ${BASE:-} >> "$O/setup.log"      # for the pictures' .hex files
	printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
	if [ $# = 3 ]; then
		cp "$O/rtl/$2" "$O/before"; sed -i "$3" "$O/rtl/$2"
		if cmp -s "$O/before" "$O/rtl/$2"; then echo "FAIL altair_emu: fault $1 changed nothing"; return 0; fi
	fi
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-DMISTER_DE25=1 -DMISTER_LW=1 "-DMIFDIR=\"$O\"" -I"$O" -I. -Isys -Isys/de25 --default-language 1800-2017 --timescale 1ns/1ps \
		--top-module altair_emu_tb --Mdir "$O/obj" tb/de25/altair_emu_tb.sv "$O"/rtl/*.v "$O"/rtl/*.sv tb/de25/altair_models.sv > "$O/build.log" 2>&1 < /dev/null ||
		{ grep -m 20 '%Error' "$O/build.log"; echo "altair_emu: FAIL (build $1)"; return 0; }
	"$O/obj/Valtair_emu_tb" "+dir=$O/p" 2>&1 < /dev/null | grep -v '^- ' > "$O/run.log" || true
}
run base &
if [ "${1:-}" = F ]; then
	run cen Altair8800.sv 's/lock_s\[1\] & ~on_off;/lock_s[1];/' &
	run turnmon Altair8800.sv 's/enable_turn_mon = status\[10\];/enable_turn_mon = 1'"'b0"';/' &
	run clk Altair8800.sv 's/\.deposit_sw(depositPB)/.deposit_sw()/' &
	run out front_panel_mapping.sv 's/leds_status\[20:35\] = addr;/leds_status[20:35] = {1'"'b0"', addr[1:15]};/' &
fi
wait; n=0
cat "$P/base/run.log"
grep -q '^altair_emu: PASS' "$P/base/run.log" || { echo "altair_emu: FAIL"; exit 1; }
[ "${1:-}" = F ] || exit 0
for f in cen turnmon clk out; do
	if grep -q '^altair_emu: FAIL' "$P/$f/run.log" && b=$(grep -m 1 '^BAD' "$P/$f/run.log"); then echo "ok   fault $f: $b"; n=$((n+1)); else echo "FAIL fault $f: not caught"; fi
done
[ $n = 4 ] && echo "altair_emu faults: PASS (4 caught)" || { echo "altair_emu faults: FAIL"; exit 1; }
