#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The LCD mask store beside the DE10's megafunction, clock by clock (gnw_mask_tb.sv), and two planted faults.
# usage: tb/de25/gnw_mask.sh ALTERA_MF_V   (needs iverilog; altera_mf.v is Intel's simulation library, not in this repository)
set -eu
cd "$(dirname "$0")/../.."
[ $# = 1 ] && [ -f "$1" ] || { echo "usage: $0 ALTERA_MF_V" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/gnw_mask; mkdir -p "$O"
S=de25/rtl/mask_rom.sv; M=$1; fails=0
sed 's/^module mask_rom\b/module mask_rom_de10/' rtl/ip/mask_rom.v > "$O/mask_rom_de10.v"
sed 's/^always @(posedge clock) q <= ram_q;/always @* q = ram_q;/' $S > "$O/early.sv"
sed 's/\.address(address)/.address({1'"'"'b0, address[14:0]})/' $S > "$O/fold.sv"
for t in early fold; do cmp -s $S "$O/$t.sv" && { echo "FAIL gnw_mask: fault $t changes nothing"; exit 1; }; done
# arm NAME FILE PATTERN: the log must have a line of PATTERN
arm() {
	iverilog -g2012 -s gnw_mask_tb -o "$O/$1.vvp" tb/de25/gnw_mask_tb.sv tb/de25/gnw_ram_model.sv de25/rtl/ram_a5.sv \
		"$O/mask_rom_de10.v" "$2" "$M" > "$O/$1.log" 2>&1 && vvp -n "$O/$1.vvp" >> "$O/$1.log" 2>&1 || true
	grep '^mask store' "$O/$1.log" || true
	if grep -q "$3" "$O/$1.log"; then echo "ok   $1"; else echo "FAIL $1"; tail -4 "$O/$1.log"; fails=1; fi
}
arm same $S '^PASS'
arm early "$O/early.sv" '^FAIL q at'
arm fold "$O/fold.sv" '^FAIL q at'
[ $fails = 0 ] && echo "PASSED gnw_mask" || { echo "FAILED gnw_mask"; exit 1; }
