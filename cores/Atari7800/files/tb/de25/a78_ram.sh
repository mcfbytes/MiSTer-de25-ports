#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's Agilex 5 RAM forms in lockstep with the DE10's text (tb/de25/a78_ram_tb.sv), and planted faults that must
# fail. Needs iverilog 12, or DE25_TB_IMAGE.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "a78_ram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/a78_ram.sh
fi
sed -E 's/\b(cache_ram|cart_ram_tdp|arm_mapper_tables|cdf_fastjump_table)/ref_\1/g' rtl/cache_ram.v > "$O/ref_ram.v"
sed -E 's/\b(cache_ram|cart_ram_tdp|arm_mapper_tables|cdf_fastjump_table)/ref_\1/g' rtl/cart_ram_tdp.sv > "$O/ref_cart.sv"
iverilog -g2012 -E -o "$O/ref_tables.pp" rtl/arm_mapper_tables.sv
sed -E 's/\b(cache_ram|cart_ram_tdp|arm_mapper_tables|cdf_fastjump_table)/ref_\1/g' "$O/ref_tables.pp" > "$O/ref_tables.sv"
iverilog -g2012 -E -o "$O/ref_jump.pp" rtl/cdf_fastjump_table.sv
sed -E 's/\b(cache_ram|cdf_fastjump_table)/ref_\1/g' "$O/ref_jump.pp" > "$O/ref_jump.sv"
one() { # OUT CART_A5
	rm -f "$1"; iverilog -g2012 -DMISTER_DE25 -s tb -o "$1" tb/de25/a78_ram_tb.sv de25/rtl/cache_ram_a5.sv "$2" rtl/arm_mapper_tables.sv rtl/cdf_fastjump_table.sv \
		"$O/ref_ram.v" "$O/ref_cart.sv" "$O/ref_tables.sv" "$O/ref_jump.sv" 2>&1 | grep -v 'sorry: constant selects' || :
	vvp -n "$1" | grep -v finish
}
f=0
r=$(one "$O/a78_ram.vvp" de25/rtl/cart_ram_tdp_a5.sv); echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() {
	sed "$2" de25/rtl/cart_ram_tdp_a5.sv > "$O/cart_bad.sv"
	if cmp -s "$O/cart_bad.sv" de25/rtl/cart_ram_tdp_a5.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	if one "$O/a78_ram_bad.vvp" "$O/cart_bad.sv" | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "request registered on the shared edge" 's/phase == 3.d3/phase == 3'"'"'d4/'
plant "answer registered a clk_sys late" 's/if (phase == 3.d0) xs_q/if (phase == 3'"'"'d4) xs_q/'
plant "the ARM not kept off the shared edge" 's/arm_en \&\& !mapper_edge/arm_en/'
[ $f = 0 ] && echo "PASSED: a78_ram" || { echo "FAILED: a78_ram"; exit 1; }
