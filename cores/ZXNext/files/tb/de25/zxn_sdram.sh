#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv on a strict chip model, in step with the DE10's text (tb/de25/zxn_sdram_tb.sv): the four CPU clocks, Layer 2 off,
# along lines and along columns, and two sets of board delays; then the DMA, in bus cycles of 2, 3 and 4 clocks, in the CPU's place. The DE10's text on the strict chip must fail, and so must each
# planted fault, with its own message, at a setting the unfaulted controller passes. `sweep` prints the SDRAM clock phases that pass.
# usage: tb/de25/zxn_sdram.sh [sweep]   env: JOBS (default 8); DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/zxn_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
python3 -I tb/de25/zxn_sdram_text.py "$out/up.sv"
S=de25/rtl/sdram_a5.sv
one() { # CONTROLLER PARAMETERS LOG
	a=; for x in $2; do a="$a -P zxn_sdram_tb.$x"; done
	run "iverilog -g2012 -s zxn_sdram_tb -o $3.v $a tb/de25/zxn_sdram_tb.sv tb/de25/zxn_sdram_model.sv $1 $out/up.sv && vvp -n $3.v; rm -f $3.v" > "$3" 2>&1
	grep -q '^PASS' "$3"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=0 DI=0" "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 0 1000 2000 3000 4000 5000 6000 7000 8000; do one $S "P=$ph N=1500 DIV=4 L2=2 $d" "$out/p$ph" & done; wait
		for ph in 0 1000 2000 3000 4000 5000 6000 7000 8000; do ! grep -q '^PASS' "$out/p$ph" || ok="$ok $ph"; done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
if one $S "P=$P OLD=1" "$out/log"; then echo "FAIL the DE10's text passes the strict chip"; fail=1
elif grep -q '^CHIP tR' "$out/log"; then echo "ok   the DE10's text fails the strict chip: $(grep -m1 '^CHIP tR' "$out/log")"
else echo "FAIL the DE10's text fails for another reason, or did not build"; tail -5 "$out/log"; fail=1; fi
J=${JOBS:-8}
arm() { # NUMBER PARAMETERS
	one $S "P=$P SEED=$1 $2" "$out/a$1" & [ $(($1 % J)) != 0 ] || wait
}
for div in 4 8 16 32; do for l2 in 0 1 2; do for d in "" "DC=2000 DI=1000"; do n=$((n + 1)); arm $n "DIV=$div L2=$l2 $d"; done; done; done
for dma in 2 3 4; do for div in 4 8 16 32; do for l2 in 0 1 2; do
	c=4000; [ $div$l2 != 42 ] || c=60000          # the case that is not the DE10's to the clock is judged by its length
	n=$((n + 1)); arm $n "DIV=$div L2=$l2 DMA=$dma N=$c"
done; done; done
wait
i=0; while [ $i -lt $n ]; do
	i=$((i + 1)); grep '^PASS\|^FAIL\|^CHIP\|^BENCH\|^DMA\|rror' "$out/a$i" | tail -8; grep -q '^PASS' "$out/a$i" || { echo "FAIL run $i"; fail=1; }
done
f=0
set -- "DIV=16 L2=2" "DIV=4 L2=1 N=20000" "DIV=8 L2=1 SEED=3 N=20000" "DIV=4 L2=1 DMA=2 SEED=3 N=20000"
k=0; for par in "$@"; do k=$((k + 1)); one $S "P=$P $par" "$out/base$k" & done; wait
k=0; for par in "$@"; do k=$((k + 1)); grep -q '^PASS' "$out/base$k" || { echo "FAIL the unfaulted controller at $par"; tail -3 "$out/base$k"; fail=1; }; done
while IFS='|' read -r name want expr; do
	f=$((f + 1)); sed "$expr" $S > "$out/f.sv"
	if cmp -s $S "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	k=0; for par in "$@"; do k=$((k + 1)); one "$out/f.sv" "P=$P $par" "$out/log$k" & done; wait
	hit=$(cat "$out"/log[0-9] | grep -m1 "^$want" || :)
	if [ -n "$hit" ]; then echo "ok   fault $name: $hit"; else echo "FAIL fault $name: no '$want'"; cat "$out"/log[0-9] | grep '^FAIL\|^BENCH\|^CHIP\|rror' | head -4; fail=1; fi
done < tb/de25/zxn_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: zxn_sdram, $n runs, $f planted faults caught" || { echo "FAILED: zxn_sdram"; exit 1; }
