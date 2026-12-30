#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The sprite planes' one write port (rtl/macross2/video_macross2.sv under MISTER_DE25) in lockstep with upstream's four writes, then planted faults.
# usage: tb/de25/nmk16_plane.sh   needs Verilator 5; env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/nmk16_plane; mkdir -p "$O"; O=$(cd "$O" && pwd)
V=rtl/macross2/video_macross2.sv
git show "${BASE:-master}:$V" | sed 's/^module video_macross2 /module video_macross2_de10 /' > "$O/de10.sv"
grep -q '^module video_macross2_de10 ' "$O/de10.sv" || { echo "FAIL nmk16_plane: the DE10 text"; exit 1; }
verilator -E -P -DMISTER_DE25 $V > "$O/de25.sv"
[ "$(grep -cE 'sprite_plane\[.*\] *<=' "$O/de25.sv")$(grep -cE 'sprite_plane\[.*\] *<=' "$O/de10.sv")" = 14 ] || { echo "FAIL nmk16_plane: the number of writes"; exit 1; }
build() {   # NAME DUT
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DSIMULATION \
		--timescale 1ps/1ps --top-module nmk16_plane_tb --Mdir "$O/$1" -o sim "$2" "$O/de10.sv" rtl/sdram_req.sv rtl/sdram_arb.sv rtl/rom_cache_n.sv \
		rtl/rom_cache_n_byte.sv rtl/rom_cache1.sv rtl/rom_cache1_byte.sv rtl/tile_prefetch_byte.sv rtl/nmk214/nmk214.sv tb/de25/nmk16_plane_tb.sv > "$O/$1.build" 2>&1 ||
		{ grep -m8 Error "$O/$1.build"; echo "FAIL nmk16_plane: $1 does not build"; exit 1; }
}
fail=0
build ok "$O/de25.sv"
for s in 1 2 4 14; do   # bits: powerins' 6-bit colour, 256 columns, flip, swap at the picture's start
	timeout 300 "$O/ok/sim" +seed=$s > "$O/ok.$s" 2>&1 || true
	grep -E '^(FAIL|END|PASS)' "$O/ok.$s" | sed "s/^/seed $s: /"; grep -q '^PASS' "$O/ok.$s" || fail=1
done
fault() {   # NAME SED
	sed -E "$2" "$O/de25.sv" > "$O/$1.sv"; cmp -s "$O/$1.sv" "$O/de25.sv" && { echo "FAIL fault $1: the edit matched nothing"; fail=1; return; }
	build "$1" "$O/$1.sv"; timeout 300 "$O/$1/sim" +seed=1 +passes=2 > "$O/$1.log" 2>&1 || true
	if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1: $(grep -m1 '^FAIL' "$O/$1.log" | cut -c1-120)"; else echo "FAIL fault $1: not seen"; fail=1; fi
}
fault clear 's/(S_CLEAR: +begin .*clr_idx\}) \+ sp_base/\1/'
fault plane 's/(sp_y \* SCREEN_W \+ sp_x\)\}) \+ sp_base/\1/'
fault colour 's/sp_wd = \{s_colour\[5:0\]/sp_wd = {1'"'b0"', s_colour[4:0]/'
fault edge 's/!spr_off && sp_x < screen_w_vis/!spr_off/'
fault reset 's/sp_we = !reset && !sp_far/sp_we = !sp_far/'
fault late 's/^(\s*)always @\(posedge clk_sys\) if \(sp_we\).*/reg sp_q; reg [17:0] sp_a; reg [9:0] sp_d; always @(posedge clk_sys) begin sp_q <= sp_we; sp_a <= sp_wa; sp_d <= sp_wd; if (sp_q) sprite_plane[sp_a] <= sp_d; end/'
[ $fail = 0 ] && echo "nmk16_plane: PASS" || { echo "nmk16_plane: FAIL"; exit 1; }
