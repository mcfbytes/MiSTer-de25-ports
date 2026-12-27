#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The change of console (tb/de25/o2_clksw_tb.sv) and planted faults that must fail. Needs iverilog 12, or DE25_TB_IMAGE.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "o2_clksw.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/o2_clksw.sh
fi
P=de25/rtl/pll.sv
one() { iverilog -g2012 -s tb -o "$O/o2_clksw.vvp" rtl/common/o2_pkg.sv tb/de25/o2_clksw_tb.sv "$1" && vvp -n "$O/o2_clksw.vvp"; }
f=0
r=$(one $P) || f=1; echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() {
	sed "$2" $P > "$O/pll_bad.sv"
	if cmp -s "$O/pll_bad.sv" $P; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	r=$(one "$O/pll_bad.sv") || { echo "FAIL fault '$1' does not compile"; f=1; return; }
	if echo "$r" | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "the select does not wait for the PLL's lock" 's/if (lk_s1\[want\]) begin/if (1) begin/'
plant "the C52 on the Jopac's clock" "s/rate = 2'd3;/rate = 2'd2;/"
plant "cfg_ready stays up while cfg_model moves" "s/ready_q <= 1'b0;//"
[ $f = 0 ] && echo "PASSED: o2_clksw" || { echo "FAILED: o2_clksw"; exit 1; }
