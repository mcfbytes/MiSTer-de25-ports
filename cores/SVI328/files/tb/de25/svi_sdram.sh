#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv and rtl/svi_sdram_arb.sv against a strict chip model (tb/de25/svi_sdram_tb.sv): downloads at every
# lane gap from 4 to 7, tape and megaROM reads, two spreads of assumed board delays at the phase built (de25/core_mhz).
# `sweep` prints the working phases; planted faults must each fail.
# usage: tb/de25/svi_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/svi_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
DUT=de25/rtl/sdram_a5.sv
one() { # NAME DUT PARAMETERS
	a=; for x in $3; do a="$a -P svi_sdram_tb.$x"; done
	run "iverilog -g2012 -s svi_sdram_tb -o $out/$1.vvp $a tb/de25/svi_sdram_tb.sv tb/de25/svi_sdram_model.sv rtl/svi_sdram_arb.sv $2 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 8000 10000 11640 13000 14000 15000 15500 16000 17000 18000 19000 19400 20000 21000 22000 23000; do
			one sw $DUT "P=$ph N=300 NDL=300 HITS=40 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
for g in 4 5 6 7; do for d in "DC=2300 DI=1200" "DC=4500 DI=2000"; do
	n=$((n + 1))
	one r $DUT "P=$P GAP=$g SEED=$n $d" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -8
done; done
# the wait is needed: without it the same download must lose bytes
if one w $DUT "P=$P NOWAIT=1"; then echo "FAIL control: a download without ioctl_wait passed"; fail=1
else echo "ok   control, no ioctl_wait: $(grep -m1 'wrote\|^FAIL' "$out/w.log")"; fi
# upstream's address mux: a download that starts inside a read must spoil a byte
if one m $DUT "P=$P N=300 NDL=600 OLDMUX=1"; then echo "FAIL control: the old address mux passed"; fail=1
else echo "ok   control, the old address mux: $(grep -m1 'MEGA\|^FAIL' "$out/m.log")"; fi
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $DUT > "$out/f$f.sv"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "P=$P N=1500 NDL=1500"; then echo "FAIL fault $name: not caught"; fail=1
	else grep -q '^FAIL\|CHIP' "$out/f.log" && echo "ok   fault $name: $(grep -m1 'CHIP\|TAPE\|MEGA\|wrote\|^FAIL' "$out/f.log")" || { echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; }; fi
done <<'F'
column_state_skipped|s/state       <= STATE_OPEN_2;/state       <= save_we ? STATE_WRITE : STATE_READ;/
capture_early|s/data_ready_delay\[CAS_LATENCY\] <= 1/data_ready_delay[CAS_LATENCY-1] <= 1/
refresh_of_the_de10|s/cycles_per_refresh  = 14'd328/cycles_per_refresh  = 14'd780/
double_refresh|s/refresh_from_idle   = cycles_per_refresh + 14'd16/refresh_from_idle   = cycles_per_refresh << 1/
no_init_wait|s/sdram_startup_cycles= 14'd12100/sdram_startup_cycles= 14'd100/
no_precharge_all|s/command     <= CMD_PRECHARGE;/command     <= CMD_NOP;/
init_refresh_too_close|s/startup_refresh_max-14'd71, /startup_refresh_max-14'd71, startup_refresh_max-14'd70, /
write_enable_late|s/dq_oe <= (state == STATE_WRITE)/dq_oe <= (state == STATE_IDLE_5)/
no_auto_precharge|s/2'b10, save_addr/2'b00, save_addr/
old_word|s/wire\[15:0\] word = fresh ? dq_i : data/wire[15:0] word = fresh ? 16'hdead : 16'hbeef/
F
[ $fail = 0 ] && echo "PASSED: svi_sdram, $n runs, $f planted faults caught" || { echo "FAILED: svi_sdram"; exit 1; }
