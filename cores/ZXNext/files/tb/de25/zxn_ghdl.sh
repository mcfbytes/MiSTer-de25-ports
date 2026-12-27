#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (every VHDL_FILE of de25/files_de25.qip), analysed and elaborated by GHDL. Elaboration only; the RAMs' Verilog
# modules are components it leaves unbound, with a warning. VHDL-2008, because about 30 port maps have an expression as their
# actual, which GHDL refuses in VHDL-93 and Quartus Prime Pro builds (SNES); then all is analysed as VHDL-93,
# as the project leaves it, where that and the units it keeps back are the only errors allowed. usage: tb/de25/zxn_ghdl.sh   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "zxn_ghdl.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/zxn_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAILED: zxn_ghdl, no VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
# the order is Quartus's own to find; here passes until nothing is left
todo=$(ls "$out"/s/*.vhd)
all=$todo
while [ -n "$todo" ]; do
	left=
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: zxn_ghdl"; exit 1; }
	todo=$left
done
for e in zxnext_top tzxplayer; do
	(cd "$out" && ghdl -e $F "$e") > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: zxn_ghdl, elaboration of $e"; exit 1; }
done
mkdir "$out/93"; F="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$out/93"; todo=$all
while :; do
	left=; : > "$out/93.log"
	for f in $todo; do ghdl -a $F "$f" >> "$out/93.log" 2>&1 || left="$left $f"; done
	[ -n "$left" ] && [ "$left" != "$todo" ] || break
	todo=$left
done
if grep 'error:' "$out/93.log" | grep -vE 'must be globally static|unit "\w+" not found|compilation error|was not analysed'; then echo "FAILED: zxn_ghdl, not VHDL-93"; exit 1; fi
echo "VHDL-93: $(grep -c 'must be globally static' "$out/93.log" || :) expressions in port maps, nothing else"
echo "PASSED: zxn_ghdl, $(echo "$files" | wc -w) files, 2 entities"
