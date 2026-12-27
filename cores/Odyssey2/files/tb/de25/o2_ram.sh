#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's one RAM in its Agilex 5 form against the DE10's text (tb/de25/o2_ram_tb.sv), and planted faults that must
# fail. Needs iverilog 12, or DE25_TB_IMAGE.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "o2_ram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/o2_ram.sh
fi
A5=de25/rtl/o2_bram_dp_a5.sv
sed 's/^module o2_bram_dp$/module ref_bram/' rtl/common/o2_bram_dp.sv > "$O/ref_bram.sv"
one() { iverilog -g2012 -s tb -o "$O/o2_ram.vvp" tb/de25/o2_ram_tb.sv "$O/ref_bram.sv" "$1" && vvp -n "$O/o2_ram.vvp"; }
f=0
r=$(one $A5) || f=1; echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() {
	sed "$2" $A5 > "$O/bram_bad.sv"
	if cmp -s "$O/bram_bad.sv" $A5; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	r=$(one "$O/bram_bad.sv") || { echo "FAIL fault '$1' does not compile"; f=1; return; }
	if echo "$r" | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "old data on a write" 's/q_a_out <= wdata_a_i;/q_a_out <= mem_q[addr_a_i];/'
plant "the .mem file not read" 's/initial \$readmemh.*/initial mem_q[0] = 0;/'
plant "port B does not write" 's/mem_q\[addr_b_i\] <= wdata_b_i;//'
[ $f = 0 ] && echo "PASSED: o2_ram" || { echo "FAILED: o2_ram"; exit 1; }
