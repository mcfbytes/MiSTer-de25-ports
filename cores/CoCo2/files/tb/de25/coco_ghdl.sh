#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it, from the list in de25/files_de25.qip: analysed and elaborated by GHDL.
# usage: tb/de25/coco_ghdl.sh   env: DE25_TB_OUT; ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null 2>&1 || { echo "coco_ghdl.sh: needs ghdl on PATH"; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/coco_ghdl.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
# 93c: mc6847pace.vhd and mc6883.vhd have plain shared variables, which VHDL-2008 refuses. The DE10 project sets no version
F="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$out"
files=$(sed -n 's/^set_global_assignment.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ -n "$files" ] || { echo "FAIL: no VHDL files in de25/files_de25.qip"; exit 1; }
# the order is Quartus's own to find; here passes until nothing is left
todo=$files
while [ -n "$todo" ]; do
	left=
	# shellcheck disable=SC2086
	for f in $todo; do ghdl -a $F "$f" > "$out/$(basename "$f").log" 2>&1 || left="$left $f"; done
	[ "$left" != "$todo" ] || { for f in $left; do grep error "$out/$(basename "$f").log" | head -5; done; echo "FAILED: coco_ghdl"; exit 1; }
	todo=$left
done
for e in mc6883 mc6847pace ttl_74ls138_p ovo "dpram_1r1w -gnumwords_a=24576 -gwidthad_a=15"; do
	# shellcheck disable=SC2086
	(cd "$out" && ghdl --elab-run $F $e --stop-time=0ns) > "$out/e.log" 2>&1 || { head -20 "$out/e.log"; echo "FAILED: coco_ghdl, elaboration of ${e%% *}"; exit 1; }
done
# shellcheck disable=SC2086
echo "PASSED: coco_ghdl, $(echo $files | wc -w) files"
