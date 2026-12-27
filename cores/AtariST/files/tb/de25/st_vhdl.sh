#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list) analysed by GHDL and written as Verilog netlists for the benches:
# OUT/stvhdl.v, modules USART_TOP, CEGen and vol_table. usage: sh tb/de25/st_vhdl.sh OUT
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/st_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
G="--std=93 -fexplicit -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
: > "$O/stvhdl.v"
for e in USART_TOP CEGen vol_table; do
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" ||
		{ grep -A3 'error' "$O/$e.err"; echo "st_vhdl: FAIL $e"; exit 1; }
	l=$(echo $e | tr 'A-Z' 'a-z')
	sed -i "s/^module $l\b/module $e/I" "$O/$e.v"
	grep -q "^module $e" "$O/$e.v" || { echo "st_vhdl: FAIL, no module $e"; exit 1; }
	! grep -i 'latch' "$O/$e.err" || { echo "st_vhdl: FAIL, latches in $e (above)"; exit 1; }
	cat "$O/$e.v" >> "$O/stvhdl.v"
done
echo "st_vhdl: $O/stvhdl.v $(wc -l < "$O/stvhdl.v") lines"
