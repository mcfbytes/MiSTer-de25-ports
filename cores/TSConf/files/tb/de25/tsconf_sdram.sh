#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/dram/sdram.v under MISTER_DE25 against a strict chip model (tb/de25/tsconf_sdram_tb.sv): start-up, both ports at their
# deadlines, a ROM in through port 1 and out through port 2. The faults in tsconf_sdram_faults.txt must each fail.
# `sweep` prints the phases that pass, for three sets of board delays (simulated: the board has the last word).
# usage: tb/de25/tsconf_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/tsconf_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # DIRECTORY PARAMETERS: sdram.v comes from DIRECTORY; the log goes there
	a=; for x in $2; do a="$a -P tsconf_sdram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -s tsconf_sdram_tb -o $1/v $a tb/de25/tsconf_sdram_tb.sv tb/de25/tsconf_sdram_model.sv $1/sdram.v && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
mkdir "$out/ok"; cp rtl/dram/sdram.v "$out/ok"
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 3000 3500 4000 4500 5000 5500 6000 6500 6878 7500 8000 8500 9000 9500 10000 10500; do
			one "$out/ok" "P=$ph N=300 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
while read -r par; do
	n=$((n + 1)); one "$out/ok" "P=$P SEED=$n $par" || fail=1
	grep -v finish "$out/ok/log" | tail -8
done <<'R'
N=60000
DC=2300 DI=1200
DC=4300 DI=1500
N=2000
R
f=0
while IFS= read -r line; do
	name=${line%%|*}; expr=${line#*|}
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"
	sed "$expr" rtl/dram/sdram.v > "$d/sdram.v"
	if cmp -s rtl/dram/sdram.v "$d/sdram.v"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$d" "P=$P N=2000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$d/log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|BENCH\|^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done < tb/de25/tsconf_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: tsconf_sdram, $n runs, $f planted faults caught" || { echo "FAILED: tsconf_sdram"; exit 1; }
