#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as de25/files_de25.qip lists it, analysed and elaborated by GHDL; `netlist FILE` also writes it as
# Verilog. VHDL-2008 because GHDL refuses non-static port actuals in 93; a state named `Release` is renamed for it.
# usage: tb/de25/sms_ghdl.sh [netlist FILE]   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "sms_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sms_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" | sed 's/\bRelease\b/EgRelease/g' > "$out/s/$(basename "$f")"; done
if grep -n 'work\.[A-Za-z0-9_]* *$' "$out"/s/*.vhd | grep -v 'entity work\|use work'; then echo "FAIL: an instance without entity or component"; exit 1; fi
if grep -n -i '^ *case .*&.* is\|with .*&.* select\|array *(.*_type.range)' "$out"/s/*.vhd | grep -v -- '-- *case'; then echo "FAIL: a form Quartus Pro refuses"; exit 1; fi
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: sms_ghdl"; exit 1; }
	todo=$left
done
(cd "$out" && ghdl -e $F system) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: sms_ghdl, elaboration"; exit 1; }
if [ "${1:-}" = netlist ]; then
	ghdl --synth $F --latches --out=verilog -gMAX_SPPL=63 system > "$2" 2> "$out/n.log" || { grep error "$out/n.log" | head; echo "FAILED: sms_ghdl, netlist"; exit 1; }
	ghdl --synth $F --latches --out=verilog video >> "$2" 2>> "$out/n.log" || { grep error "$out/n.log" | head; exit 1; }
	grep -i 'warning' "$out/n.log" | sed "s#$out/s/##" | sort -u | head -40
fi
echo "PASSED: sms_ghdl, $(echo "$files" | wc -w) files"
