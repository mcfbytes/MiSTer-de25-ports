#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The drives' RAMs of de25/rtl/iecdrv_misc_a5.sv in lockstep with upstream's (tb/de25/vic20_iecram_tb.sv), and one
# planted fault. Not covered: iecdrv_mem with INITFILE (the 1541 ROM), an altera_syncram. Status: de25/NOTES.md, "Checks".
# usage: tb/de25/vic20_iecram.sh   env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE (iverilog 12), VIC20_BASE, VIC20_UP
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
BASE=${VIC20_BASE:-4386b36}
# upstream's text: from git, or from the directory VIC20_UP (`git archive` of the base) where there is no history
up() { if [ -n "${VIC20_UP:-}" ]; then cat "$VIC20_UP/$1"; else git show "$BASE:$1"; fi; }
[ -f "$O/iec_up.sv" ] && rm "$O/iec_up.sv"
up rtl/iec_drive/iecdrv_misc.sv | tr -d '\r' | sed -e 's/^module iecdrv_\(\w*\)/module up_\1/' \
	-e 's/parameter DATAWIDTH, ADDRWIDTH,/parameter DATAWIDTH = 8, ADDRWIDTH = 8,/' -e 's/parameter ADDRWIDTH)/parameter ADDRWIDTH = 13)/' > "$O/iec_up.sv"
[ "$(grep -c '^module up_' "$O/iec_up.sv")" = 3 ] || { echo "FAIL: upstream's iecdrv_misc.sv is not what the edits expect"; exit 1; }
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:/w" -w /w "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
# ram_a5.sv's a5_tdp alone: its other modules need altera_syncram
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
echo 'module a5_dpram_difclk #(parameter addr_width_a = 8, data_width_a = 8, addr_width_b = 8, data_width_b = 8, mem_init_file = " ") (input clock0, input [addr_width_a-1:0] address_a, input [data_width_a-1:0] data_a, input enable_a, wren_a, cs_a, output [data_width_a-1:0] q_a, input clock1, input [addr_width_b-1:0] address_b, input [data_width_b-1:0] data_b, input enable_b, wren_b, cs_b, output [data_width_b-1:0] q_b); endmodule' > "$O/difclk_stub.sv"
one() { run "iverilog -g2012 -s vic20_iecram_tb -o $O/iecram.vvp tb/de25/vic20_iecram_tb.sv $1 $O/iec_up.sv $O/a5_tdp.sv $O/difclk_stub.sv && vvp -n $O/iecram.vvp" | grep -v finish; }
fail=0
r=$(one de25/rtl/iecdrv_misc_a5.sv || :); echo "$r"; echo "$r" | grep -q '^PASS' || fail=1
sed 's/wire \[7:0\] merged = (rb/wire [7:0] merged = (8'"'"'hff/' de25/rtl/iecdrv_misc_a5.sv > "$O/iec_bad.sv"
if cmp -s "$O/iec_bad.sv" de25/rtl/iecdrv_misc_a5.sv; then echo "FAIL the fault did not apply"; fail=1
elif one "$O/iec_bad.sv" | grep -q '^FAIL [1-9]'; then echo "ok   fault caught: a bit's write does not keep its byte"
else echo "FAIL the fault was not caught"; fail=1; fi
[ $fail = 0 ] && echo "PASSED: vic20_iecram" || { echo "FAILED: vic20_iecram"; exit 1; }
