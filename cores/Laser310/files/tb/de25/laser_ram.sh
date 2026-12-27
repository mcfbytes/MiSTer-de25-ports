#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/laser_ram_a5.sv and vz_sector_ram_a5.sv answer as upstream's RAMs do (laser_ram_tb.sv), and the bench sees an
# spram without its own-data register.
# usage: tb/de25/laser_ram.sh   (needs iverilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/laser_ram
mkdir -p "$O"
sed 's/^module \(spram\|dpram\|sprom_wr\|sprom\)\b/module up_\1/' rtl/spram.sv rtl/dpram.sv rtl/sprom.v > "$O/up.sv"
[ "$(grep -c '^module up_' "$O/up.sv")" = 4 ] || { echo "laser_ram: FAIL, upstream's four modules are not there"; exit 1; }
cp de25/rtl/laser_ram_a5.sv "$O/good.sv"
sed 's/own_s <= wren & clken/own_s <= 1'"'"'b0/' de25/rtl/laser_ram_a5.sv > "$O/plant.sv"
if cmp -s "$O/good.sv" "$O/plant.sv"; then echo "laser_ram: FAIL, the fault was not planted"; exit 1; fi
for v in good plant; do
	iverilog -g2012 -s tb -o "$O/$v.vvp" tb/de25/laser_ram_tb.sv tb/de25/laser_stubs.sv "$O/up.sv" "$O/$v.sv" \
		de25/rtl/vz_sector_ram_a5.sv de25/rtl/ram_a5.sv
	vvp -n "$O/$v.vvp" > "$O/$v.log"
	echo "$v: $(grep -E '^(DONE|FAIL)' "$O/$v.log" | tail -1)"
done
if grep -q '^DONE' "$O/good.log" && grep -q '^FAIL' "$O/plant.log"; then echo "laser_ram: PASS"
else grep -h '^  ' "$O/good.log" | head; echo "laser_ram: FAIL"; exit 1; fi
