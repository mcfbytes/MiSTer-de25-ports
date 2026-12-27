#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change of region (tb/de25/a78_clksw_tb.sv) at several phases between the two PLLs, and planted faults that must
# fail. Needs iverilog 12, or DE25_TB_IMAGE.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "a78_clksw.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/a78_clksw.sh
fi
one() { # PLL START
	iverilog -g2012 -s tb -P tb.PAL_START=$2 -o "$O/a78_clksw.vvp" tb/de25/a78_clksw_tb.sv tb/de25/a78_sdram_chip.sv "$1" \
		de25/rtl/sdram_a5.sv de25/rtl/cart_ram_tdp_a5.sv de25/rtl/cache_ram_a5.sv && vvp -n "$O/a78_clksw.vvp" | grep -v finish
}
f=0
for st in 0 1234 5000 9999 16000; do r=$(one de25/rtl/pll.sv $st); echo "$r"; echo "$r" | grep -q '^OK' || f=1; done
plant() {
	sed "$2" de25/rtl/pll.sv > "$O/pll_bad.sv"
	if cmp -s "$O/pll_bad.sv" de25/rtl/pll.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	if one "$O/pll_bad.sv" 1234 | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "the select moves with no hold before it" 's/if (s_quiet\[1\] && &cnt) begin sel/if (1) begin sel/'
plant "the hold ends with the select" 's/ST_SEL:  if (&cnt) st <= ST_RUN;/ST_SEL: begin busy <= 1'"'"'b0; st <= ST_IDLE; end/'
plant "the hold is never raised" 's/busy <= 1.b1;//'
[ $f = 0 ] && echo "PASSED: a78_clksw" || { echo "FAILED: a78_clksw"; exit 1; }
