#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, analysed and elaborated by GHDL from the list in de25/files_de25.qip.
# With `netlist FILE`, also writes `cv_console` as Verilog for the whole-core lint (coleco_lint.sh).
# usage: tb/de25/coleco_ghdl.sh [netlist FILE]   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "coleco_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/coleco_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out"
# ram_a5.vhd is the framework's and stands on a Verilog module: the lint reads the RAMs as Verilog
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip | grep -v ram_a5)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
if grep -n ': *work\.[A-Za-z0-9_]* *$' "$out"/s/*.vhd; then echo "FAIL: an instance without entity or component"; exit 1; fi
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: coleco_ghdl"; exit 1; }
	todo=$left
done
(cd "$out" && ghdl -e $F cv_console) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: coleco_ghdl, elaboration"; exit 1; }
if [ "${1:-}" = netlist ]; then
	# without --latches an inferred latch is an error
	ghdl --synth $F --out=verilog cv_console > "$2" 2> "$out/n.log" || { grep error "$out/n.log" | head; echo "FAILED: coleco_ghdl, netlist"; exit 1; }
	if grep -i 'warning\|latch' "$out/n.log" | sed "s#$out/s/##" | sort -u | grep .; then echo "FAILED: coleco_ghdl, netlist warnings"; exit 1; fi
fi
echo "PASSED: coleco_ghdl, $(echo "$files" | wc -w) files"
