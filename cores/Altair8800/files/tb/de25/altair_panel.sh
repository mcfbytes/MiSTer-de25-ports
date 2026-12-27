#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# altair_panel_tb.sv: the packed background, the byte RAM and the front panel of this branch against upstream's.
#   altair_panel.sh          both texts as written, in the simulator's order of the clocked blocks
#   altair_panel.sh netlist  both panels as yosys builds them: every register takes the value of before the edge, as in the chip
#   altair_panel.sh faults   six frames of the netlist run with each planted fault, after the same run without one: swap (the two pixels of a byte), early (a ROM one clock
#                            early), leds (the LEDs taken on every clock), black (colour 0 below the picture)
# usage: tb/de25/altair_panel.sh [netlist | faults]   (Verilator 5, yosys with slang; minutes)
# env: DE25_TB_OUT (default tb/out/de25), BASE (upstream's commit or a directory with its text)
set -eu
cd "$(dirname "$0")/../.."
P=${DE25_TB_OUT:-tb/out/de25}/altair_panel; mkdir -p "$P"; P=$(cd "$P" && pwd)
plant() { cp "$O/rtl/$1" "$O/before"; sed -i "$2" "$O/rtl/$1"; if cmp -s "$O/before" "$O/rtl/$1"; then echo "FAIL altair_panel: the fault changed nothing"; exit 1; fi; }
run() { # NAME: base, netlist or a fault's name
	O=$P/$1; rm -rf "$O"; mkdir -p "$O/rtl"
	python3 -B -I tb/de25/altair_upstream.py "$O" ${BASE:-} > "$O/setup.log"
	cp rtl/display/cursor.v rtl/display/d_flip_flop.v rtl/display/delay.v rtl/display/front_panel.sv rtl/core/ram_memory.v \
		de25/rtl/altair_ram_a5.sv de25/rtl/sram_image_a5.sv de25/rtl/ram_a5.sv "$O/rtl/"
	case $1 in
	base|netlist) ;;
	swap) plant sram_image_a5.sv 's/lo ? m\[7:4\] : m\[3:0\]/lo ? m[3:0] : m[7:4]/' ;;
	early) plant sram_image_a5.sv 's/always @(posedge clock) r <= m;/always @(*) r = m;/' ;;
	leds) plant front_panel.sv 's/else if (vga_v_blank & ~vb_d)/else/' ;;
	black) plant sram_image_a5.sv "s/oob ? 4'd15/oob ? 4'd0/" ;;
	*) echo "unknown fault $1"; exit 1 ;;
	esac
	N=; V=
	if [ "$1" != base ]; then
		N=-DNETLIST=1; V="$O/up_front_panel_nl.v $O/front_panel_nl.v"
		nl up_front_panel up_sram_image "$O/upstream.sv" tb/de25/altair_models.sv
		nl front_panel sram_image "$O"/rtl/cursor.v "$O"/rtl/delay.v "$O"/rtl/d_flip_flop.v "$O"/rtl/front_panel.sv "$O"/rtl/sram_image_a5.sv "$O"/rtl/ram_a5.sv tb/de25/altair_models.sv
		rm "$O/rtl/front_panel.sv"
		sed -i 's/^module up_front_panel /module up_front_panel_text /' "$O/upstream.sv"
		grep -q '^module up_front_panel_text ' "$O/upstream.sv" || { echo "altair_panel: FAIL (upstream's panel is still there)"; exit 1; }
	fi
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-DMISTER_DE25=1 $N "-DMIFDIR=\"$O\"" --default-language 1800-2017 --timescale 1ns/1ps --top-module altair_panel_tb --Mdir "$O/obj" \
		tb/de25/altair_panel_tb.sv "$O/upstream.sv" "$O"/rtl/*.v "$O"/rtl/*.sv $V tb/de25/altair_models.sv > "$O/build.log" 2>&1 < /dev/null ||
		{ grep -m 20 '%Error' "$O/build.log"; echo "altair_panel: FAIL (build)"; exit 1; }
	"$O/obj/Valtair_panel_tb" ${SHORT:+"+short"} > "$O/run.log" 2>&1 < /dev/null || true
	grep -v '^- ' "$O/run.log" | tail -25
}
nl() { # TOP ROM FILE...: TOP as a netlist, its picture ROMs left as modules
	top=$1; rom=$2; shift 2
	yosys -m slang -p "read_slang --std 1800-2017 --error-limit 0 --allow-use-before-declare -DMISTER_DE25=1 --timescale 1ns/1ps --unroll-limit 200000 \
		--blackboxed-module $rom --top $top $*; proc; opt; flatten; opt; memory_map; opt; simplemap t:\$bwmux; clean; rename $top ${top}_nl; write_verilog -noattr $O/${top}_nl.v" \
		> "$O/${top}_nl.log" 2>&1 < /dev/null || { grep -m 10 -E 'ERROR|error' "$O/${top}_nl.log"; echo "altair_panel: FAIL (netlist of $top)"; exit 1; }
}
case ${1:-base} in
base|netlist) run "${1:-base}"; grep -q '^altair_panel: PASS' "$O/run.log" ;;
fault) run "$2"; if grep -q '^altair_panel: FAIL' "$O/run.log" && grep -q '^DIFF ' "$O/run.log"; then echo "ok   fault $2: caught"; else echo "FAIL fault $2: not caught"; fi ;;
faults)
	export SHORT=1
	sh "$0" netlist > "$P/netlist.log" 2>&1 || { tail "$P/netlist.log"; echo "altair_panel faults: FAIL (the unfaulted panel does not pass)"; exit 1; }
	tail -1 "$P/netlist.log"; n=0
	for f in swap early leds black; do sh "$0" fault $f > "$P/$f.log" 2>&1 & done; wait
	for f in swap early leds black; do grep -m 1 '^DIFF' "$P/$f.log" || :; v=$(tail -1 "$P/$f.log"); echo "$v"; case $v in ok*) n=$((n+1)) ;; esac; done
	[ $n = 4 ] && echo "altair_panel faults: PASS (4 caught)" || { echo "altair_panel faults: FAIL ($n of 4 caught)"; exit 1; } ;;
*) echo "usage: altair_panel.sh [netlist | faults]"; exit 1 ;;
esac
