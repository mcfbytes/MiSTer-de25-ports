#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A second file soon after a cartridge (tb/de25/o2_load_tb.sv), and planted faults that must fail. Needs verilator 5
# and a C++ compiler. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/o2_load; mkdir -p "$O"
command -v verilator >/dev/null || { echo "o2_load.sh: needs verilator" >&2; exit 2; }
P=rtl/cart/o2_load.sv
one() {
	rm -rf "$O/obj"
	verilator --binary --timing -j 1 -Wno-fatal -Wno-lint -Wno-style -DMISTER_DE25 -Irtl/cart --top-module tb --Mdir "$O/obj" -o sim \
		rtl/common/o2_pkg.sv rtl/cart/cart_pkg.sv rtl/common/o2_bram_dp.sv "$1" tb/de25/o2_load_tb.sv > "$O/build.log" 2>&1 ||
		{ tail -20 "$O/build.log"; return 1; }
	"$O/obj/sim"
}
f=0
r=$(one $P) || f=1; echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() {
	sed "$2" $P > "$O/load_bad.sv"
	if cmp -s "$O/load_bad.sv" $P; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	r=$(one "$O/load_bad.sv") || { echo "FAIL fault '$1' does not compile"; f=1; return; }
	if echo "$r" | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "no wait, as upstream" "s/assign wait_o  .*/assign wait_o = 1'b0;/"
plant "the wait misses the byte moves" "s/(state != S_FONT);/(state != S_FONT) \&\& (state != S_MOVE);/"
plant "the wait is up during a download" "s/(state != S_IDLE) && (state != S_CART) &&/(state != S_IDLE) \&\&/"
[ $f = 0 ] && echo "PASSED: o2_load" || { echo "FAILED: o2_load"; exit 1; }
