#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change of TV mode (tb/de25/vic20_clksw_tb.sv) at several phases between the two PLLs, and planted faults that must
# fail. Needs iverilog 12, or DE25_TB_IMAGE. Status: see de25/NOTES.md, "Checks".
# usage: tb/de25/vic20_clksw.sh   env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "vic20_clksw.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/vic20_clksw.sh
fi
one() { # PLL START [PARAMETER]
	iverilog -g2012 -DMISTER_DE25=1 -s tb -P tb.NTSC_START=$2 ${3:+-P tb.$3} -o "$O/vic20_clksw.vvp" tb/de25/vic20_clksw_tb.sv \
		tb/de25/vic20_sdram_model.sv "$1" rtl/sdram.sv sys/de25/de25_sdram_clk.sv && vvp -n "$O/vic20_clksw.vvp" | grep -v finish
}
f=0
for st in 0 1234 5000 9999 16000; do r=$(one de25/rtl/pll.sv $st); echo "$r"; echo "$r" | grep -q '^OK' || f=1; done
plant() {
	sed "$2" de25/rtl/pll.sv > "$O/pll_bad.sv"
	if cmp -s "$O/pll_bad.sv" de25/rtl/pll.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	r=$(one "$O/pll_bad.sv" 1234 || :)
	if echo "$r" | grep -q '^BAD'; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; f=1; fi
}
plant "the clocks move with the memories busy" 's/ST_DRAIN: if (s_park\[1\] & s_idle\[1\]) begin/ST_DRAIN: begin/'
plant "the DDR is not waited for" 's/if (s_park\[1\] & s_idle\[1\])/if (s_park[1])/'
plant "the reset is never raised" 's/quiesce <= 1.b1; rhold <= 1.b1;/quiesce <= 1\x27b1;/'
r=$(one de25/rtl/pll.sv 1234 OLD_INIT=1 || :)
if echo "$r" | grep -q 'bytes lost [1-9]'; then echo "ok   fault caught: the controller restarts at the unlock at once"
else echo "FAIL fault 'the controller restarts at the unlock at once' not caught"; f=1; fi
[ $f = 0 ] && echo "PASSED: vic20_clksw" || { echo "FAILED: vic20_clksw"; exit 1; }
