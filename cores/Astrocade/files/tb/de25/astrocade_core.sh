#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Is the word a block RAM shows while it writes ever used? BALLY runs one program (astrocade_core_tb.sv) on
# de25/rtl/bram_a5.vhd with the new word shown, as on the DE10, and with an undefined one, as on Agilex 5: every pin must
# be the same at every clock, and still with the word undefined for 4 clocks more (the margin, a step of 2 clocks), but
# not for 5: that is the planted fault, and it must be seen.
# usage: tb/de25/astrocade_core.sh [CLOCKS]   (needs GHDL and iverilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
n=${1:-1000000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}/astrocade_core"; O=$(cd "${DE25_TB_OUT:-tb/out/de25}/astrocade_core" && pwd)
sh tb/de25/astrocade_vhdl.sh "$O"
for v in RDW_NEW RDW_X RDW_LATE=4 RDW_LATE=5; do
	iverilog -g2012 -DAST_$v -s tb -o "$O/$v.vvp" tb/de25/astrocade_core_tb.sv tb/de25/astrocade_stubs.sv de25/rtl/ram_a5.sv "$O/bally.v"
	vvp -n "$O/$v.vvp" "+o=$O/$v.txt" "+n=$n" > "$O/$v.log"
	echo "$v: $(grep -E 'DONE|FAIL' "$O/$v.log" || echo 'FAIL no result')"
done
f=0
grep -q '^DONE' "$O/RDW_NEW.log" && grep -q '^DONE' "$O/RDW_X.log" && grep -q '^DONE' "$O/RDW_LATE=5.log" || { echo "FAIL a run did not end"; f=1; }
w=$(sed -n 's/^DONE .* clocks, \([0-9]*\) memory writes, \([0-9]*\) lit.*/\1 \2/p' "$O/RDW_NEW.log")
[ "${w% *}" -gt 1000 ] && [ "${w#* }" -gt 1000 ] || { echo "FAIL the program did not write, or drew nothing"; f=1; }
cmp "$O/RDW_NEW.txt" "$O/RDW_X.txt" || { echo "FAIL the undefined word reaches a pin"; f=1; }
cmp "$O/RDW_NEW.txt" "$O/RDW_LATE=4.txt" || { echo "FAIL the margin after a write is less than 4 clocks"; f=1; }
if cmp -s "$O/RDW_NEW.txt" "$O/RDW_LATE=5.txt"; then echo "FAIL the planted fault was not seen"; f=1; fi
[ $f = 0 ] && echo "astrocade_core: PASS" || { echo "astrocade_core: FAIL"; exit 1; }
