#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The disk requests (rtl/wd1793.sv) and the SDRAM's clients (rtl/SDRAM_MUX.v), tb/de25/fm7_bus_tb.sv. The control is the same
# files without MISTER_DE25, upstream's text: it has both faults and must fail in both benches.
# usage: tb/de25/fm7_bus.sh [fdc|mux]   (default both)   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/fm7_bus.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
MUX=rtl/SDRAM_MUX.v
one() { # NAME TOP FLAGS FILES
	run "iverilog -g2012 $3 -s $2 -o $out/$1.vvp tb/de25/fm7_bus_tb.sv rtl/wd1793.sv $MUX rtl/KANJI.v $4 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1 || :
	grep -q '^PASS' "$out/$1.log"
}
fail=0
for b in ${*:-fdc mux}; do
	case $b in fdc|mux) ;; *) echo "usage: fm7_bus.sh [fdc|mux]" >&2; exit 2;; esac
	one "$b" "fm7_${b}_tb" -DMISTER_DE25 "de25/rtl/ram_a5.sv de25/rtl/fm7_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv" || fail=1
	grep '^PASS\|^FAIL\|error\| at ' "$out/$b.log" | head -12 || :
	# VERILATOR picks the plain model of upstream's altsyncram
	if one "$b-up" "fm7_${b}_tb" -DVERILATOR rtl/wd1793_dpram.v; then echo "FAIL control $b: upstream's text passed"; fail=1
	elif grep -q '^FAIL fm7' "$out/$b-up.log"; then echo "ok   control $b: $(grep '^FAIL fm7' "$out/$b-up.log")"
	else echo "FAIL control $b: did not run"; tail -3 "$out/$b-up.log"; fail=1; fi
	[ "$b" = mux ] || continue
	# without the clock between a tape word and a kanji word the controller sees one long request
	sed 's/ & SD_READY & ~tape_on & ~kanji_d;/ \& SD_READY;/' rtl/SDRAM_MUX.v > "$out/SDRAM_MUX.v"
	cmp -s rtl/SDRAM_MUX.v "$out/SDRAM_MUX.v" && { echo "FAIL fault no_gap: the edit matched nothing"; fail=1; }
	MUX=$out/SDRAM_MUX.v
	if one gap fm7_mux_tb -DMISTER_DE25 "de25/rtl/ram_a5.sv de25/rtl/fm7_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv"; then echo "FAIL fault no_gap: not caught"; fail=1
	elif grep -q '^FAIL fm7' "$out/gap.log"; then echo "ok   fault no_gap: $(grep '^FAIL fm7' "$out/gap.log")"
	else echo "FAIL fault no_gap: did not run"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: fm7_bus" || { echo "FAILED: fm7_bus"; exit 1; }
