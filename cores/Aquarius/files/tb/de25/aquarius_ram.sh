#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/gen_dpram_a5.sv holds a disabled port's word as altsyncram does (aquarius_ram_tb.sv), and the bench sees a
# port that ignores its enable.
# usage: tb/de25/aquarius_ram.sh   (needs iverilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/aquarius_ram
mkdir -p "$O"
# a5_tdp alone: ram_a5.sv's other modules need Altera's altera_syncram
sed -n '/^module a5_tdp /,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
for v in AQ_GOOD AQ_PLANT; do
	iverilog -g2012 -D$v -s tb -o "$O/$v.vvp" tb/de25/aquarius_ram_tb.sv de25/rtl/gen_dpram_a5.sv "$O/a5_tdp.sv"
	vvp -n "$O/$v.vvp" > "$O/$v.log"
	echo "$v: $(grep -E '^(DONE|FAIL)' "$O/$v.log" | tail -1)"
done
if grep -q '^DONE' "$O/AQ_GOOD.log" && grep -q '^FAIL' "$O/AQ_PLANT.log" && ! grep -q '^DONE' "$O/AQ_PLANT.log"; then
	echo "aquarius_ram: PASS"
else echo "aquarius_ram: FAIL"; exit 1; fi
