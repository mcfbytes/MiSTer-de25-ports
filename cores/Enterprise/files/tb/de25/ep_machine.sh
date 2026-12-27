#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine on both texts, the DE10's and the DE25's (tb/de25/ep_machine_tb.sv), T80 included, with a program of our own in
# the ROM (ep_machine.py): RAM, ROM and its write protection, keyboard, joysticks, every video mode, sound, the SD card and the
# floppy read, written and read back, both kinds of interrupt; at 4, 8 and 16 MHz. The program's reports, the blocks asked for
# and a still picture's sum must be the same on both; the DE25's SDRAM chip is strict. The two texts are not in step (the reset
# ends 4 clocks later here), so nothing that depends on time is compared. At 4 MHz the core's own reset, 1.04 s after power-on,
# comes before the program's end, which then runs again: what is compared is what it said since the last reset. Then planted faults that must each show.
# sys/ is the DE25's text on both sides, sd_card.sv included (it needs C21). usage: tb/de25/ep_machine.sh [F]
# Needs Verilator 5 and GHDL.   env: DE25_TB_OUT (default tb/out/de25); JOBS (default 8); SPEEDS (default "0 1 2")
set -eu
SPEEDS=${SPEEDS:-0 1 2}
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ep_machine; rm -rf "${O:?}"; mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/ep_t80.sh "$O"
python3 -I tb/de25/ep_machine.py > "$O/rom.hex"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
{ printf '`ifdef MISTER_DE25\n`define EP_BUS 45\n`else\n`define EP_BUS 48\n`endif\n'      # upstream's emu has the older, wider bus
  sed -n '/^module hps_io/,/^);/p' sys/hps_io.sv | sed 's/\[45:0\] HPS_BUS/[`EP_BUS:0] HPS_BUS/'; cat tb/de25/ep_machine_host.svh; } > "$O/hps_io.sv"
sed "s|^initial for .*|initial if (init_file == \" \") for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0; else \$readmemh(\"$O/rom.hex\", mem);|" \
	tb/de25/ep_syncram.sv > "$O/syncram.sv"
grep -q rom.hex "$O/syncram.sv" || { echo "FAILED: ep_machine, ep_syncram.sv changed"; exit 1; }
{ printf '`define MISTER_DE25\n'; for f in math.sv video_freak.sv video_mixer.sv video_freezer.sv gamma_corr.sv scandoubler.v hq2x.sv sd_card.sv; do echo "\`include \"sys/$f\""; done; printf '`undef MISTER_DE25\n'; } > "$O/shared10.sv"
sed 's/^`undef.*//;s/^`define.*//' "$O/shared10.sv" > "$O/shared25.sv"
CORE="rtl/cpu.v rtl/memory.v rtl/interrupts.v rtl/keyboard.v rtl/mouse.v rtl/audio.v rtl/video.v rtl/spi.v rtl/usd.v rtl/wd17xx.v rtl/ep.v Enterprise.sv"
build() { # NAME de10|de25 SOURCES: builds from the tree SOURCES (rtl/, Enterprise.sv, de25/rtl/)
	d=$O/$1; mkdir -p "$d"; fl=; for f in $CORE; do fl="$fl $3/$f"; done
	if [ "$2" = de25 ]; then x="-DMISTER_DE25=1 $O/shared25.sv $O/syncram.sv sys/de25/de25_sdram_clk.sv de25/rtl/ram_a5.sv $3/de25/rtl/ep_ram_a5.sv $3/de25/rtl/sdram_de25.sv de25/rtl/pll.sv de25/rtl/pll32.sv"
	else
		sed "s|^always @(posedge clock) q <= mem\[a\];|initial \$readmemh(\"$O/rom.hex\", mem);\n&|" rtl/rom.v > "$d/rom.v"
		grep -q '^initial .readmemh' "$d/rom.v" || { echo "rtl/rom.v changed"; return 1; }
		x="$O/shared10.sv $d/rom.v rtl/dprs.v rtl/sdram.v sys/ltc2308.sv"
	fi
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-assign unique --x-initial 0 -Wno-lint -Wno-style -Wno-fatal -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-COMBDLY -Wno-INITIALDLY -Wno-BLKSEQ \
		--timescale 1ps/1ps -I"$O" -I. -Irtl -Isys --top-module ep_machine_tb --Mdir "$d/obj" -o m $x $fl "$O/hps_io.sv" "$O/t80.v" \
		tb/de25/ep_machine_tb.sv tb/de25/ep_sdram_model.sv > "$d/build.log" 2>&1 < /dev/null || { echo "FAILED: ep_machine, build $1"; grep -m8 '%Error' "$d/build.log"; tail -3 "$d/build.log"; return 1; }
}
sim() { "$O/$1/obj/m" "+SPEED=$2" "+LIMIT=${3:-2800}" > "$O/$1/log$2" 2>&1 || :; awk '/^RESET/ { n = 0; next } /^[RHF]/ { s[n++] = $0 } END { for (i = 0; i < n; i++) print s[i] }' "$O/$1/log$2" > "$O/$1/said$2"; }
judge() { # NAME SPEED: 0 if the two sides agree and all was seen
	l=$O/$1/log$2; why=
	grep -q '^END' "$l" || why="no end"
	grep -q '^R [0-9]* e0' "$l" && [ "$(grep -c '^FRAME' "$l")" = 2 ] || why="$why; the program did not finish"
	if [ "$1" != de10 ]; then
		cmp -s "$O/de10/said$2" "$O/$1/said$2" || why="$why; $(diff "$O/de10/said$2" "$O/$1/said$2" | grep -c '^>') lines differ, first: $(diff "$O/de10/said$2" "$O/$1/said$2" | grep -m2 '^[<>]' | tr '\n' ' ')"
		grep -q '^CHIPSUM 0 errors' "$l" || why="$why; $(grep -m1 '^CHIP ' "$l") $(grep '^CHIPSUM' "$l")"
	fi
	awk '/^SEEN/ { gsub(",", ""); ok = $5 >= 100 && $8 > 200 && $10 >= 3 && $11 >= 5 && $13 >= 2 } /^FRAME/ { if ($8 < 24 || $6 * 4 < $4) low = 1 } END { exit !(ok && !low) }' "$l" || why="$why; too little was seen"
	[ -z "$why" ]
}
build de10 de10 . & build de25 de25 . & wait
[ -x "$O/de10/obj/m" ] && [ -x "$O/de25/obj/m" ] || { echo "FAILED: ep_machine, a build"; exit 1; }
for s in $SPEEDS; do sim de10 $s & sim de25 $s & done; wait
fail=0
for s in $SPEEDS; do
	for t in de10 de25; do
		if judge $t $s; then echo "ok   $t, speed $s: $(grep '^SEEN' "$O/$t/log$s") $(grep '^CHIPSUM' "$O/$t/log$s") $(tail -n 5 "$O/$t/log$s" | grep -m1 '^FRAME')"
		else echo "FAIL $t, speed $s: $why"; grep '^SEEN\|^FRAME\|^CHIP' "$O/$t/log$s" | tail -5; fail=1; fi
	done
done
n=0
if [ "${1:-}" = F ] && [ $fail = 0 ]; then
	while IFS='%' read -r name file expr; do
		n=$((n + 1)); t=$O/t$n; mkdir -p "$t/de25"; cp -r rtl Enterprise.sv "$t/"; cp -r de25/rtl "$t/de25/"
		sed "$expr" "$file" > "$t/$file"
		if cmp -s "$file" "$t/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		{ build "f$n" de25 "$t" && sim "f$n" 2 700; } & [ $((n % ${JOBS:-8})) != 0 ] || wait
	done < tb/de25/ep_machine_faults.txt
	wait; k=0
	while IFS='%' read -r name file expr; do
		k=$((k + 1)); [ -f "$O/f$k/log2" ] || { echo "FAIL fault $name: not run"; fail=1; continue; }
		if judge "f$k" 2; then echo "FAIL fault $name: not caught"; fail=1; else echo "ok   fault $name: $(echo "$why" | cut -c1-150)"; fi
	done < tb/de25/ep_machine_faults.txt
fi
[ $fail = 0 ] && echo "PASSED: ep_machine, speeds $SPEEDS, $n planted faults caught" || { echo "FAILED: ep_machine"; exit 1; }
