#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change of region (tb/de25/intv_clksw_tb.sv) at several phases between the two PLLs, and planted faults that must
# fail. Needs iverilog 12, or DE25_TB_IMAGE. Status: see de25/NOTES.md, "Checks".
# usage: tb/de25/intv_clksw.sh   env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "intv_clksw.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/intv_clksw.sh
fi
one() { # PLL START
	iverilog -g2012 -DMISTER_DE25=1 -s tb -P tb.PAL_START=$2 -o "$O/intv_clksw.vvp" tb/de25/intv_clksw_tb.sv \
		tb/de25/intv_sdram_model.sv "$1" rtl/intv/sdram.sv && vvp -n "$O/intv_clksw.vvp" | grep -v finish
}
f=0
for st in 0 1234 5000 9999 16000; do r=$(one de25/rtl/pll.sv $st); echo "$r"; echo "$r" | grep -q '^OK' || f=1; done
plant() {
	sed "$2" de25/rtl/pll.sv > "$O/pll_bad.sv"
	if cmp -s "$O/pll_bad.sv" de25/rtl/pll.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	r=$(one "$O/pll_bad.sv" 1234 || :)
	if echo "$r" | grep -q '^BAD'; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; f=1; fi
}
plant "the select moves with no wait before it" 's/ST_DRAIN: if (&cnt) begin sel/ST_DRAIN: begin sel/'
plant "the reset is never raised" 's/tgt <= want; rhold <= 1.b1;/tgt <= want;/'
[ $f = 0 ] && echo "PASSED: intv_clksw" || { echo "FAILED: intv_clksw"; exit 1; }
