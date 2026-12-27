#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/intv/sdram.sv's DE25 text against a strict chip model, beside upstream's text (tb/de25/intv_sdram_tb.sv): both
# regions at the phase built (de25/core_mhz, de25/vid_mhz) over two spreads of assumed board delays. `sweep` prints
# the phases that work. Planted faults must each fail. Status: see de25/NOTES.md, "Checks".
# usage: tb/de25/intv_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), INTV_BASE,
#      INTV_UP (a directory with upstream's rtl/, where there is no git history)
set -eu
cd "$(dirname "$0")/../.."
BASE=${INTV_BASE:-808bbcb}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/intv_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
if [ -n "${INTV_UP:-}" ]; then cat "$INTV_UP/rtl/intv/sdram.sv"; else git show "$BASE:rtl/intv/sdram.sv"; fi | sed 's/^module sdram$/module sdram_de10/' > "$out/ref.sv"
grep -q '^module sdram_de10' "$out/ref.sv" || { echo "FAIL: no upstream controller at $BASE"; exit 1; }
one() { # NAME DUT PARAMETERS
	run "iverilog -g2012 -DMISTER_DE25=1 -s intv_sdram_tb -o $out/$1.vvp $3 tb/de25/intv_sdram_tb.sv tb/de25/intv_sdram_model.sv $2 $out/ref.sv && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
p() { a=; for x in $1; do a="$a -P intv_sdram_tb.$x"; done; echo "$a"; }
if [ "${1:-}" = sweep ]; then
	for t in 23280 20834; do for d in "DO=2500 DC=2300 DI=1200" "DO=3000 DC=3300 DI=1500" "DO=3500 DC=4500 DI=2000"; do
		ok=
		for ph in 10000 11500 12500 13500 14500 15500 16200 17000 18000 18600 19500 20500 21500 22500; do
			one sw rtl/intv/sdram.sv "$(p "T=$t P=$ph N=400 $d")" && ok="$ok $ph" || :
		done
		echo "T $t, $d: phases that pass:${ok:- none}"
	done; done
	exit 0
fi
phase() { grep -o '@[0-9]*ps' "$1" | tr -dc 0-9; }
PN=$(phase de25/core_mhz); PP=$(phase de25/vid_mhz); fail=0; n=0
for d in "DO=2500 DC=2300 DI=1200" "DO=3000 DC=3300 DI=1500"; do for tp in "23280 $PN" "20834 $PP"; do
	set -- $tp; n=$((n + 1))
	one r rtl/intv/sdram.sv "$(p "T=$1 P=$2 SEED=$n $d")" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -12
done; done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" rtl/intv/sdram.sv > "$out/f$f.sv"
	if cmp -s rtl/intv/sdram.sv "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "$(p "T=20834 P=$PP N=500")"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f.log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|READ\|refreshes in\|clocks\|did not\|^FAIL' "$out/f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; fi
done <<'F'
no_trcd_wait|s/state    <= STATE_OPEN_1;/state    <= STATE_OPEN_2;/
capture_early|s/data_ready_delay\[CAS_LATENCY\] <= 1;/data_ready_delay[CAS_LATENCY-1] <= 1;/
one_clock_late|s/if(data_ready_delay\[0\]) ready <= 1'b1;/if(fresh) ready <= 1'b1;/
old_word|s/wire \[15:0\] word = fresh ? dq_in : data;/wire [15:0] word = data;/
refresh_as_de10|s/cycles_per_refresh  = 14'd160/cycles_per_refresh  = 14'd780/
no_second_init_refresh|s/startup_refresh_max-15)/startup_refresh_max+15)/
short_refresh|s/STATE_IDLE_7: state <= STATE_IDLE_6;/STATE_IDLE_7: state <= STATE_IDLE;/
no_auto_precharge|s/2'b10, save_addr\[22:14\]/2'b00, save_addr[22:14]/
masks_swapped|s/assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A\[12:11\];/assign {SDRAM_DQML,SDRAM_DQMH} = SDRAM_A[12:11];/
F
[ $fail = 0 ] && echo "PASSED: intv_sdram, $n runs, $f planted faults caught" || { echo "FAILED: intv_sdram"; exit 1; }
