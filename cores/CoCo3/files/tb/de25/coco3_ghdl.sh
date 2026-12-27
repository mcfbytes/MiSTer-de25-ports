#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, from the list in de25/files_de25.qip: analysed and elaborated by GHDL,
# and the overlay's copy simulated beside upstream's text (coco3_ovo_tb.vhd).
# usage: tb/de25/coco3_ghdl.sh   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "coco3_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/coco3_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
# 93c as the other CoCo port: the project sets no VHDL version
F="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/^set_global_assignment.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
# the order is Quartus's own to find; here passes until nothing is left
todo=$files
while [ -n "$todo" ]; do
	left=
	# shellcheck disable=SC2086
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: coco3_ghdl"; exit 1; }
	todo=$left
done
for e in COCO_ROM_CART COCO_ROM_32K COCO_ROM_8K COCO_ROM_16 coco3_Char_ROM ovo; do
	# shellcheck disable=SC2086
	(cd "$out" && ghdl --elab-run $F $e --stop-time=0ns) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: coco3_ghdl, elaboration of ${e%% *}"; exit 1; }
done
# the overlay's copy beside upstream's text; then with one bit of the slice wrong, and without its enable
mkdir -p "$out/up"
ghdl -a --std=08 --work=up --workdir="$out/up" rtl/OVO.vhd
ovo() { # FILE: prints the bench's verdict
	rm -rf "$out/w"; mkdir -p "$out/w"
	ghdl -a --std=08 --workdir="$out/w" "$1" && ghdl -a --std=08 --workdir="$out/w" -P"$out/up" tb/de25/coco3_ovo_tb.vhd &&
	(cd "$out/w" && ghdl --elab-run --std=08 --workdir="$out/w" -P"$out/up" coco3_ovo_tb) 2>&1 | grep 'OVO \|differs\|rror' | sed 's/.*(report note): //'
}
v=$(ovo de25/rtl/OVO_a5.vhd) || :; echo "overlay: $v"
case $v in "OVO PASS"*) ;; *) echo "FAILED: coco3_ghdl, the overlay differs from upstream's"; exit 1;; esac
for e in "s/char_v(4-i):=/char_v(i):=/" "s/IF i_ce='1' THEN/IF true THEN/"; do
	sed "$e" de25/rtl/OVO_a5.vhd > "$out/f.vhd"; cmp -s de25/rtl/OVO_a5.vhd "$out/f.vhd" && { echo "FAILED: coco3_ghdl, a fault matched nothing"; exit 1; }
	v=$(ovo "$out/f.vhd" | grep 'OVO ') || :; case $v in "OVO BAD"*) echo "ok   fault $e: $v";; *) echo "FAILED: coco3_ghdl, fault $e not caught: $v"; exit 1;; esac
done
# shellcheck disable=SC2086
echo "PASSED: coco3_ghdl, $(echo $files | wc -w) files"
