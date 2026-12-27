#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v under MISTER_DE25 (tb/de25/archie_sdram_tb.sv): in lockstep with upstream's text, then on a strict chip with
# Archie.sv's own loader and random MEMC cycles: the start-up, tRFC, three downloads at the lane's pace begun in the middle
# of the machine's traffic and ended as soon as the player can; and the mean access
# must not be longer than with upstream's text. Planted faults must each fail. `sweep` prints working phases.
# usage: tb/de25/archie_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/archie_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/archie_text.py "$out/ok"
one() { # TOP DIRECTORY PARAMETERS: the core's text comes from DIRECTORY; the log goes there
	a=; for x in $3; do a="$a -P archie_$1_tb.$x"; done
	run "iverilog -g2012 -I$2 -s archie_$1_tb -o $2/v $a tb/de25/archie_sdram_tb.sv tb/de25/archie_sdram_model.sv $2/sdram.v $2/sdram_eq.v $2/sdram_up.v && vvp -n $2/v" > "$2/log" 2>&1
	grep -q '^PASS' "$2/log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 496 992 1488 1984 2480 2976 3472 3968 4464 4960 5456 5952 6448; do
			one strict "$out/ok" "P=$ph NOPS=3000 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
while read -r top par; do
	n=$((n + 1)); [ "$top" != strict ] || par="P=$P $par"
	one "$top" "$out/ok" "SEED=$n $par" || fail=1
	grep -v 'finish\|warning: Static' "$out/ok/log" | tail -8
done <<'R'
eq
eq
eq
strict NOPS=60000
strict DC=2300 DI=1200
strict DC=4300 DI=2000
strict GAP=6
strict GAP=9
speed IDLE=1
speed IDLE=3
speed IDLE=12
R
one strict "$out/ok" "P=$P NOPS=6000" || { echo "FAIL the faults' own setting without a fault"; tail -4 "$out/ok/log"; fail=1; }
f=0
while IFS='|' read -r name top file expr; do
	case $name in '#'*) continue;; esac
	f=$((f + 1)); d="$out/f$f"; mkdir "$d"; cp "$out/ok/"*.v "$out/ok/loader.vh" "$d"
	sed "$expr" "$out/ok/$file" > "$d/$file"
	if cmp -s "$out/ok/$file" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	[ "$top" != strict ] && par= || par="P=$P NOPS=6000"
	if one "$top" "$d" "$par"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$d/log"; then echo "ok   fault $name: $([ "$top" = eq ] && grep -m1 BENCH "$d/log" || grep -m1 'CHIP\|BENCH\|^FAIL' "$d/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
done < tb/de25/archie_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: archie_sdram, $n runs, $f planted faults caught" || { echo "FAILED: archie_sdram"; exit 1; }
