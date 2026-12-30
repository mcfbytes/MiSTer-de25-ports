#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# ROM loads from DDR through the core's loader (escapekids_load_tb.sv): this board's text must bring every word, and the DE10's
# text must be seen to stop after 48 words (NOTES.md, "DDR load").   usage: escapekids_load.sh <scratch folder>   needs iverilog
set -eu
out=$1; mkdir -p "$out"
cd "$(dirname "$0")/../.."
J=rtl/vendor/jtcores/modules/jtframe
bad=0
want() {   # <PASS|FAIL> <what> <bytes> <what hps_io adds to the length> [defines]
	w=$1 t=$2 l=$3 a=$4; shift 4
	iverilog -g2012 -s test -o "$out/l.vvp" -DLEN="$l" -DADDS="$a" -DJTFRAME_HEADER=4 "-DJTFRAME_PROM_START=26'h6E0000" "$@" tb/de25/escapekids_load_tb.sv \
		$J/target/mister/hdl/jtframe_mister_dwnld.v $J/hdl/sdram/jtframe_dwnld.v $J/hdl/ram/jtframe_rpwp_ram.v
	r=$(vvp -n "$out/l.vvp") || true
	printf '%s\n' "$r" | grep '^  ' || true
	v=$(printf '%s\n' "$r" | grep -x 'PASS\|FAIL' || echo 'did not run')
	if [ "$v" = "$w" ]; then echo "ok   $t: $v"; else echo "BAD  $t: $v, expected $w"; bad=1; fi
}
want PASS "this board's loader, 262148 bytes" 262148 1 -DMISTER_DE25
want PASS "this board's loader, 1284 bytes" 1284 1 -DMISTER_DE25
want FAIL "the DE10's text, 1284 bytes" 1284 0
rm -f "$out/l.vvp"
[ $bad = 0 ] && echo "escapekids_load: PASS" || { echo "escapekids_load: FAIL"; exit 1; }
