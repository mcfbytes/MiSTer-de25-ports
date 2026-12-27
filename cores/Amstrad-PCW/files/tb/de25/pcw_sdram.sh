#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model, with the Z80's bus at all four speeds (tb/de25/pcw_sdram_tb.sv): the
# start-up, every read, every byte written, the refresh rate. Planted faults must each fail. `sweep` prints working phases.
# usage: tb/de25/pcw_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pcw_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
S=de25/rtl/sdram_a5.sv
one() { # DIRECTORY PARAMETERS: sdram_a5.sv comes from DIRECTORY; the log goes there
	a=; for x in $2; do a="$a -P pcw_sdram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -s pcw_sdram_tb -o $1/v $a tb/de25/pcw_sdram_tb.sv tb/de25/pcw_sdram_model.sv rtl/ce_generator.sv $1/sdram_a5.sv && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
if [ "${1:-}" = sweep ]; then
	i=0
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		i=$((i + 1))
		for ph in 4000 6000 7812 8500 9500 10500 11500 12500 13000 14000 15000; do
			mkdir "$out/s$i.$ph"; cp $S "$out/s$i.$ph/"
			one "$out/s$i.$ph" "P=$ph N=3000 SPEED=3 $d" & [ $ph != 10500 ] || wait
		done
		wait; ok=
		for ph in 4000 6000 7812 8500 9500 10500 11500 12500 13000 14000 15000; do ! grep -q '^PASS' "$out/s$i.$ph/log" || ok="$ok $ph"; done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
A='SPEED=3 PF=0 PR=1 PW=8 PS=100'; B='SPEED=3 PF=1 PR=1 PW=1 PS=8'; C='SPEED=3 PF=1 PR=1 PW=2 PS=70 GAP=1'
while read -r par; do
	n=$((n + 1)); mkdir "$out/r$n"; cp $S "$out/r$n/"; one "$out/r$n" "P=$P SEED=$n $par" &
done <<R
SPEED=0
SPEED=1
SPEED=2
SPEED=3
$A
$B
$C
SPEED=2 DC=2300 DI=1200
SPEED=2 DC=4500 DI=2000
R
wait
for k in $(seq $n); do
	grep -q '^PASS' "$out/r$k/log" || fail=1
	grep -v 'finish\|warning: Static' "$out/r$k/log" | tail -8
done
# with a failing unmodified run every fault would look caught
[ $fail = 0 ] || { echo "FAILED: pcw_sdram, before any planted fault"; exit 1; }
# Each fault runs with settings and seeds that the unmodified text has passed above: accesses in a row, rare ones, and small
# groups after a quiet spell, where an idle refresh holds a write back while the CPU goes on. One FAIL is enough.
fault() { # NUMBER NAME EXPRESSION
	mkdir "$out/f$1" "$out/g$1" "$out/h$1"; sed "$3" $S > "$out/f$1/sdram_a5.sv"; cp "$out/f$1/sdram_a5.sv" "$out/g$1/"; cp "$out/f$1/sdram_a5.sv" "$out/h$1/"
	if cmp -s $S "$out/f$1/sdram_a5.sv"; then echo "FAIL fault $2: the edit matched nothing"; return; fi
	for d in "$out/f$1" "$out/g$1" "$out/h$1"; do
		case $d in "$out/f$1") one "$d" "P=$P SEED=5 $A";; "$out/g$1") one "$d" "P=$P SEED=6 $B";; *) one "$d" "P=$P SEED=7 $C";; esac || :
		if grep -q '^FAIL' "$d/log"; then echo "ok   fault $2: $(grep -m1 'CHIP\|BENCH\|^FAIL' "$d/log")"; return; fi
		grep -q '^PASS' "$d/log" || { echo "FAIL fault $2: did not run"; tail -3 "$d/log"; return; }
	done
	echo "FAIL fault $2: not caught"
}
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); fault $f "$name" "$expr" > "$out/fault$f" & [ $((f % 7)) != 0 ] || wait
done < tb/de25/pcw_sdram_faults.txt
wait
for k in $(seq $f); do cat "$out/fault$k"; grep -q '^ok' "$out/fault$k" || fail=1; done
[ $fail = 0 ] && echo "PASSED: pcw_sdram, $n runs, $f planted faults caught" || { echo "FAILED: pcw_sdram"; exit 1; }
