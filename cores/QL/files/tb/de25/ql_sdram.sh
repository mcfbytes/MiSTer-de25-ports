#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv under MISTER_DE25 against a strict chip model, in step with the DE10's text (tb/de25/ql_sdram_tb.sv). First the
# DE10's text without the charge its wires keep: it must fail, for undriven write data. Then the new text at the CPU's
# fastest and at mixed speeds, and planted faults that must each fail. `sweep` prints the SDRAM clock phases that pass.
# usage: tb/de25/ql_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ql_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/ql_text.py "$out/ok"
one() { # DIRECTORY PARAMETERS: both sdram files come from DIRECTORY; the log goes there
	a=; for x in $2; do a="$a -P ql_sdram_tb.$x"; done
	run "iverilog -g2012 -s ql_sdram_tb -o $1/v $a tb/de25/ql_sdram_tb.sv tb/de25/ql_sdram_model.sv $1/sdram.sv $1/sdram_up.sv && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=0 DI=0" "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 4464 5208 5952 6696 7440 8184 8928 9672 10416; do
			one "$out/ok" "P=$ph N=2000 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
if one "$out/ok" "P=$P UP=1 N=500"; then echo "FAIL the DE10's text passes the strict chip: the model does not see its fault"; fail=1
elif grep -q 'write data not driven' "$out/ok/log"; then echo "ok   the DE10's text fails the strict chip: write data not driven"
else echo "FAIL the DE10's text fails for another reason, or did not build"; tail -5 "$out/ok/log"; fail=1; fi
for par in "" "FAST=0" "DC=2000 DI=1000" "DC=4500 DI=2000 FAST=0"; do
	n=$((n + 1)); one "$out/ok" "P=$P SEED=$n $par" || fail=1
	grep -v 'finish\|warning: Static' "$out/ok/log" | tail -8
done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"; cp "$out/ok/sdram_up.sv" "$d"
	sed "$expr" "$out/ok/sdram.sv" > "$d/sdram.sv"
	if cmp -s "$out/ok/sdram.sv" "$d/sdram.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$d" "P=$P N=2000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$d/log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|BENCH\|^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done < tb/de25/ql_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: ql_sdram, $n runs, $f planted faults caught" || { echo "FAILED: ql_sdram"; exit 1; }
