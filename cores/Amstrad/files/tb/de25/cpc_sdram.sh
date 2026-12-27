#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v under MISTER_DE25 against a strict chip model, with the gate array and the core's own clock enables, tape
# loader and ioctl_wait (tb/de25/cpc_sdram_tb.sv): the start-up, CPU and video at their deadlines, a tape downloaded at
# the lane's pace and at random paces and read back whole. Planted faults must each fail. `sweep` prints working phases.
# usage: tb/de25/cpc_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/cpc_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/cpc_text.py "$out/ok"
GA="rtl/GA40010/ga40010.sv rtl/GA40010/rslatch.v rtl/GA40010/casgen_sync.v rtl/GA40010/syncgen_sync.v rtl/GA40010/video.sv"
one() { # DIRECTORY PARAMETERS: cpc_text.vh and sdram.v come from DIRECTORY; the log goes there
	a=; for x in $2; do a="$a -P cpc_sdram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -I$1 -s cpc_sdram_tb -o $1/v $a tb/de25/cpc_sdram_tb.sv tb/de25/cpc_sdram_model.sv $GA $1/sdram.v && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 4000 6000 7812 8500 9500 10500 11500 12500 13000 14000 15000; do
			one "$out/ok" "P=$ph NDL=300 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
while read -r par; do
	n=$((n + 1)); one "$out/ok" "P=$P SEED=$n $par" || fail=1
	grep -v 'finish\|warning: Static' "$out/ok/log" | tail -8
done <<'R'
GAP=5 NDL=65536
GAP=5 DC=2300 DI=1200
GAP=5 DC=4500 DI=2000
GAP=6
GAP=7
RND=1 NDL=16384
R
f=0
while IFS='|' read -r name file expr; do
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"; cp "$out/ok/cpc_text.vh" "$out/ok/sdram.v" "$d"
	sed "$expr" "$out/ok/$file" > "$d/$file"
	if cmp -s "$out/ok/$file" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$d" "P=$P NDL=2048"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$d/log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|BENCH\|^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done < tb/de25/cpc_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: cpc_sdram, $n runs, $f planted faults caught" || { echo "FAILED: cpc_sdram"; exit 1; }
