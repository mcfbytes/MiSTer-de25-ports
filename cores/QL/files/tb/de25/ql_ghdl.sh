#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (every VHDL_FILE of de25/files_de25.qip), analysed and elaborated by GHDL. Elaboration only.
# usage: tb/de25/ql_ghdl.sh [NETLIST]   NETLIST: written there as Verilog too, with rtl/ipc.v's generic.   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "ql_ghdl.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ql_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
# VHDL-93, as QL.qsf leaves it
F="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAILED: ql_ghdl, no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: ql_ghdl"; exit 1; }
	todo=$left
done
for e in t8049_notri; do
	(cd "$out" && ghdl -e $F "$e") > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: ql_ghdl, elaboration of $e"; exit 1; }
done
if [ -n "${1:-}" ]; then
	(cd "$out" && ghdl --synth $F --latches --out=verilog -ggate_port_input_g=0 t8049_notri) > "$1" 2> "$out/nl.log" ||
		{ grep -A3 error "$out/nl.log"; echo "FAILED: ql_ghdl, netlist"; exit 1; }
fi
echo "PASSED: ql_ghdl, $(echo "$files" | wc -w) files, 1 entity"
