#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (every VHDL_FILE of de25/files_de25.qip), analysed and elaborated by GHDL from PC88MiSTer down. The
# Verilog under it (jt03, jtopna, ps2mouse, the RAM forms) stays unbound: pc88_elab.sh has it. Elaboration only.
# usage: tb/de25/pc88_ghdl.sh   env: DE25_TB_OUT; ghdl on PATH
# Two passes. Quartus reads these files as VHDL-93 (the qsf sets no version): the first pass does too, and lets only an expression
# for a port pass, which Quartus Prime Pro takes (the SNES port has them). The second is VHDL-2008, where `vmode` is a reserved word: renamed in the copy.
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "pc88_ghdl.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pc88_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
G="-fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared"
files=$(sed -n 's/.*VHDL_FILE *\[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$files" | wc -w)" -gt 90 ] || { echo "FAILED: pc88_ghdl, too few VHDL files in de25/files_de25.qip"; exit 1; }
mkdir "$out/s"
# comments outside ASCII are dropped: the files are in a Japanese encoding
for f in $files; do LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$out/s/$(basename "$f")"; done
# the order is Quartus's own to find; here passes until nothing is left
pass() { # VERSION: the logs of the files left over go to stdout
	mkdir "$out/$1"; todo=$(ls "$out"/s/*.vhd)
	while [ -n "$todo" ]; do
		left=
		for f in $todo; do ghdl -a --std=$1 $G --workdir="$out/$1" "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
		[ "$left" != "$todo" ] || { for f in $left; do cat "$out/$(basename "$f").log"; done; return; }
		todo=$left
	done
}
pass 93 | grep 'error' | grep -v 'actual expression must be globally static\|ghdl:error: compilation error' > "$out/93.bad" || :
[ ! -s "$out/93.bad" ] || { cut -c1-240 "$out/93.bad" | head -40; echo "FAILED: pc88_ghdl, VHDL-93"; exit 1; }
sed -i 's/\bvmode\b/vmode_n/gI' "$out"/s/*.vhd
pass 08 | grep 'error' > "$out/08.bad" || :
[ ! -s "$out/08.bad" ] || { cut -c1-240 "$out/08.bad" | head -40; echo "FAILED: pc88_ghdl"; exit 1; }
F="--std=08 $G --workdir=$out/08"
(cd "$out" && ghdl -e $F PC88MiSTer) > "$out/e.log" 2>&1 || { grep -v 'not bound' "$out/e.log" | head -20; echo "FAILED: pc88_ghdl, elaboration"; exit 1; }
# only Verilog may be missing, and three under a generate that is off (USE_OPN is 5, sramuse is false): pc88_elab.sh reads the netlist,
# where one of them would be an instance of an unknown module
bad=$(grep -i 'not bound' "$out/e.log" | grep -v 'warning: port "' | grep -vi '"\(jt03\|jtopna\|ps2mouse\|pc88_ram1w1r\|a5_[a-z_]*\|opn\|opna\|sramcont\)"' || true)
[ -z "$bad" ] || { echo "$bad" | head; echo "FAILED: pc88_ghdl, a component without an entity"; exit 1; }
echo "PASSED: pc88_ghdl, $(echo "$files" | wc -w) files"
