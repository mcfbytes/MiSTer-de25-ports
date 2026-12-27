#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, analysed in the order of de25/files_de25.qip and elaborated by GHDL,
# which stops at a latch (no --latches).
# With `netlist FILE`, also writes `oricatmos` as Verilog for the whole-core lint (oric_top.sh).
# usage: tb/de25/oric_ghdl.sh [netlist FILE]   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "oric_ghdl.sh: needs ghdl on PATH"; exit 2; }
python3 -I tb/de25/oric_vhdl.py >/dev/null || { echo "FAILED: oric_ghdl, tb/de25/oric_vhdl.py"; exit 1; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/oric_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
# VHDL-1993, as the project (no VHDL_INPUT_VERSION); microdisc uses std_logic_arith
F="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/^set_global_assignment -name VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do
	# comments hold UTF-8, which GHDL's VHDL-1993 may refuse
	LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"
	ghdl -a $F "$out/s/$(basename "$f")" > "$out/a.log" 2>&1 || { echo "$f"; head -20 "$out/a.log"; echo "FAILED: oric_ghdl"; exit 1; }
done
# the Verilog parts (psg, keyboard, joystick, wd1793, floppy_track) stay black boxes
if [ "${1:-}" = netlist ]; then
	ghdl --synth $F --out=verilog oricatmos > "$2" 2> "$out/n.log" || { grep error "$out/n.log" | head; echo "FAILED: oric_ghdl, netlist"; exit 1; }
else
	ghdl --synth $F --out=none oricatmos > "$out/n.log" 2>&1 || { grep error "$out/n.log" | head; echo "FAILED: oric_ghdl, elaboration"; exit 1; }
fi
grep -i 'warning' "$out/n.log" | grep -v 'not bound' | sed "s#$out/s/##" | sort -u | head -40 || :
echo "PASSED: oric_ghdl, $(echo "$files" | wc -w) files"
