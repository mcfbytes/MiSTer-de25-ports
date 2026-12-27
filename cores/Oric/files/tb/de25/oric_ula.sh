#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The ULA's DE25-Nano copy against upstream's text (oric_ula_tb.vhd), and two planted faults in the new register.
# usage: tb/de25/oric_ula.sh   needs ghdl on PATH; env DE25_TB_OUT (default tb/out/de25), DE25_TB_BASEDIR (upstream's tree)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "oric_ula.sh: needs ghdl" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/oric_ula.XXXXXX"); trap 'rm -rf "$O"' EXIT
ascii() { LC_ALL=C tr -cd '\11\12\15\40-\176'; }
{ if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/rtl/ula.vhd"; else git show c4cf449:rtl/ula.vhd; fi; } | ascii | sed 's/^entity ula is/entity ula_ref is/;s/^architecture RTL of ula is/architecture RTL of ula_ref is/' > "$O/ref.vhd"
grep -q '^entity ula_ref is' "$O/ref.vhd" && grep -q 'of ula_ref is' "$O/ref.vhd" || { echo "FAILED: oric_ula, upstream's entity line has moved"; exit 1; }
ascii < de25/rtl/ula_a5.vhd > "$O/dut.vhd"
run() { # NAME DUT CLOCKS
	mkdir "$O/$1"; G="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$O/$1"
	# shellcheck disable=SC2086
	{ ghdl -a $G "$O/ref.vhd" "$2" tb/de25/oric_ula_tb.vhd && ghdl --elab-run $G oric_ula_tb "-gN=$3" --ieee-asserts=disable; } > "$O/$1.log" 2>&1 || :
	grep -q '^PASS' "$O/$1.log" && ! grep -q '^FAIL' "$O/$1.log"
}
fail=0
run main "$O/dut.vhd" 20000000 || fail=1; tail -5 "$O/main.log"
for n in 47 49; do   # the clear one character early, one late
	sed "s/lCTR_H >= 48/lCTR_H >= $n/" "$O/dut.vhd" > "$O/f$n.vhd"
	cmp -s "$O/dut.vhd" "$O/f$n.vhd" && { echo "FAIL fault $n: the edit matched nothing"; fail=1; }
	if run "f$n" "$O/f$n.vhd" 600000; then echo "FAIL fault $n: not caught"; fail=1
	elif grep -q '^FAIL' "$O/f$n.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/f$n.log")"
	else echo "FAIL fault $n: did not run"; tail -3 "$O/f$n.log"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: oric_ula" || { echo "FAILED: oric_ula"; exit 1; }
