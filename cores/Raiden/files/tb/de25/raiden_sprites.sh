#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The sprite path with the DE25's two-clock table scan beside the DE10 text, each at its board's DDR read time
# (raiden_sprites_tb.sv): the same pixels, and at least as many sprites a line when every tile is a cache miss.
# Read times in clocks of 12.5 ns: DE10 172 ns, this board 404 ns (ddr_ll) and 457 ns (plain port), MemTest's 4-word reads.
# usage: tb/de25/raiden_sprites.sh   needs verilator, iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/raiden_sprites
mkdir -p "$O"; O=$(cd "$O" && pwd)
for f in raiden_sprite_mainbus Raiden_sprite_renderer; do
	iverilog -E -g2012 -DMISTER_DE25 -o "$O/$f.sv" "rtl/Raiden/$f.sv"
	iverilog -E -g2012 -o "$O/$f.p" "rtl/Raiden/$f.sv"
	sed -E "s/^module $f\b/module ${f}_de10/" "$O/$f.p" > "$O/${f}_de10.sv"
	grep -q "^module ${f}_de10" "$O/${f}_de10.sv" || { echo "FAIL raiden_sprites: the DE10 copy of $f"; exit 1; }
done
# NAME DIR-WITH-THE-DE25-TEXT L10 L25: result line in $r
run() {
	verilator --binary --timing -j 2 -O3 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -DMISTER_DE25 \
		-GL10="$3" -GL25="$4" --top-module raiden_sprites_tb --Mdir "$O/obj_$1" -o tb rtl/common/savestate.sv rtl/common/savestate_ram.sv \
		rtl/Raiden/raiden_ddr_if.sv rtl/Raiden/raiden_sprite_ddr_client.sv rtl/Raiden/raiden_sprite_rom_cache.sv \
		"$2/raiden_sprite_mainbus.sv" "$2/Raiden_sprite_renderer.sv" "$O/raiden_sprite_mainbus_de10.sv" "$O/Raiden_sprite_renderer_de10.sv" \
		tb/de25/raiden_sprites_tb.sv > "$O/$1.build" 2>&1 || { grep -m8 -E '%Error|error:' "$O/$1.build"; echo "FAIL raiden_sprites: $1 does not build"; exit 1; }
	timeout 600 "$O/obj_$1/tb" > "$O/$1.log" 2>&1 || true
	rm -rf "$O/obj_$1"; r=$(grep -m1 -E '^(PASS|FAIL)' "$O/$1.log" || echo "no verdict")
}
fail=0
for l in 33 37; do run "ok$l" "$O" 14 $l; grep -E '^(lists|all)' "$O/ok$l.log" || true; [ "$r" = PASS ] || { echo "FAIL raiden_sprites at $l clocks: $r"; fail=1; }; done
bad() {   # NAME FILE SED L25
	mkdir -p "$O/f"; cp "$O/raiden_sprite_mainbus.sv" "$O/Raiden_sprite_renderer.sv" "$O/f/"
	sed -i -E "$3" "$O/f/$2"
	[ "$3" = "" ] || ! cmp -s "$O/$2" "$O/f/$2" || { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/f" 14 "$4"
	if [ "$r" = FAIL ]; then echo "ok   fault $1: $(grep -E '^(lists|all)' "$O/$1.log" | tr '\n' ';')"; else echo "FAIL fault $1 not seen: $r"; fail=1; fi
}
bad lane  raiden_sprite_mainbus.sv  's/copy_idx\[1:0\] == 2.d2/copy_idx[1:0] == 2'"'"'d3/' 33
bad ahead Raiden_sprite_renderer.sv "s/spr_addr <= \{entry_idx - 9'd1, 2'd0\};/spr_addr <= {entry_idx, 2'd0};/" 33
bad slow  Raiden_sprite_renderer.sv '' 120
rm -rf "$O/f"
[ $fail = 0 ] && echo "raiden_sprites: PASS" || { echo "raiden_sprites: FAIL"; exit 1; }
