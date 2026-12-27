#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/Pla1_a5.vhd on a clock enable is rtl/Pla1.vhd on the gated clock (aquarius_pla1_tb.vhd), and the bench sees
# an enable that comes one clock late.
# usage: tb/de25/aquarius_pla1.sh   (needs GHDL)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/aquarius_pla1
rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
G="--std=08 -frelaxed --workdir=$O"
# shellcheck disable=SC2086
{
	ghdl -a $G --work=up rtl/Pla1.vhd
	ghdl -a $G -P"$O" de25/rtl/Pla1_a5.vhd tb/de25/aquarius_pla1_tb.vhd
	(cd "$O" && ghdl -e $G -P"$O" aquarius_pla1_tb)
}
for v in false true; do
	# shellcheck disable=SC2086
	(cd "$O" && ghdl -r $G -P"$O" aquarius_pla1_tb -gPLANT=$v) > "$O/$v.log" 2>&1 || true
	echo "planted fault $v: $(grep -oE '(DONE|FAIL) .*' "$O/$v.log" | tail -1)"
done
if grep -q DONE "$O/false.log" && ! grep -q FAIL "$O/false.log" && grep -q FAIL "$O/true.log"; then echo "aquarius_pla1: PASS"
else echo "aquarius_pla1: FAIL"; exit 1; fi
