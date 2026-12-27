#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram2_a5.sv with rtl/coco_mem_fetch.sv and the CPU's slot loop against a strict chip model
# (tb/de25/coco3_sdram_tb.sv), at every CPU speed, cache hits 0 and 40 %, two spreads of assumed board delays, at the phase
# built (de25/core_mhz). At each speed the CPU must get at least the cycles that upstream's schedule gives it.
# `sweep` prints the working phases; planted faults must each fail.
# usage: tb/de25/coco3_sdram.sh [sweep]   env: DE25_TB_OUT, JOBS (simulations at once), DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
DUT=de25/rtl/sdram2_a5.sv
if [ "${1:-}" = _one ]; then # DIR NAME DUT PARAMETERS: one simulation, its log in DIR/NAME.log
	out=$2; n=$3; d=$4; shift 4
	a=; for x in "$@"; do a="$a -P coco3_sdram_tb.$x"; done
	# shellcheck disable=SC2086
	{ iverilog -g2012 -DMISTER_DE25 -s coco3_sdram_tb -o "$out/$n.vvp" $a tb/de25/coco3_sdram_tb.sv tb/de25/coco3_sdram_model.sv \
		rtl/coco_mem_fetch.sv "$d" && vvp -n "$out/$n.vvp"; } > "$out/$n.log" 2>&1 || echo "ERROR: exit $?" >> "$out/$n.log"
	rm -f "$out/$n.vvp"; exit 0
fi
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/coco3_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
# runs the lines "NAME DUT PARAMETERS" of $out/jobs, JOBS at a time
pool() {
	if command -v iverilog >/dev/null 2>&1; then xargs -P "${JOBS:-$(nproc)}" -L 1 sh tb/de25/coco3_sdram.sh _one "$out" < "$out/jobs"
	else docker run --rm -i --cpus "${JOBS:-1}" --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" \
		xargs -P "${JOBS:-1}" -L 1 sh tb/de25/coco3_sdram.sh _one "$out" < "$out/jobs"; fi
}
passed() { grep -q '^PASS' "$out/$1.log"; }
cycles() { sed -n 's/^CYCLES \([0-9]*\)$/\1/p' "$out/$1.log"; }
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9)
if [ "${1:-}" = sweep ]; then
	phases="0 500 1000 1500 2000 2500 3000 3500 4000 4500 5000 5500 6000 6500 7000 7500 8000 8500"
	: > "$out/jobs"
	for d in 2000/1000 3300/1500 4500/2500; do for ph in $phases; do echo "s${d%/*}_$ph $DUT P=$ph LINES=12 DC=${d%/*} DI=${d#*/}"; done; done > "$out/jobs"
	pool; fail=0
	for d in 2000/1000 3300/1500 4500/2500; do
		ok=; for ph in $phases; do
			if passed "s${d%/*}_$ph"; then ok="$ok $ph"; elif ! grep -q '^FAIL' "$out/s${d%/*}_$ph.log"; then echo "FAIL phase $ph did not run"; tail -2 "$out/s${d%/*}_$ph.log"; fail=1; fi
		done
		echo "DC=${d%/*} DI=${d#*/}: phases that pass:${ok:- none}"
	done
	# the phase built must work at the middle setting, and the sweep must have found both of its edges
	passed "s3300_$P" || { echo "FAIL the phase built, $P"; fail=1; }
	{ passed s3300_0 || passed s3300_8500; } && { echo "FAIL the sweep finds no edge"; fail=1; }
	[ $fail = 0 ] && echo "PASSED: coco3_sdram sweep" || { echo "FAILED: coco3_sdram sweep"; exit 1; }
	exit 0
fi
fail=0; n=0
# the bench's gate is the core's, line for line
gate() { tr -d '\r' < "$1" | sed -n '/^wire slot_end = /,/^assign sdram_cpu_soon\|^wire sdram_cpu_soon/p' | sed 's/^assign sdram_cpu_soon/wire sdram_cpu_soon/'; }
gate rtl/coco3fpga.sv > "$out/g1"; gate tb/de25/coco3_sdram_tb.sv > "$out/g2"
if [ "$(wc -l < "$out/g1")" = 4 ] && cmp -s "$out/g1" "$out/g2"; then echo "ok   the gate is rtl/coco3fpga.sv's"; else echo "FAIL the gate differs from rtl/coco3fpga.sv"; fail=1; fi
# upstream's schedule and refresh rate, for its CPU cycles; the chip model rejects it, only the count is read
sed -e '/STATE_DLY2:$/{n;s/STATE_DLY3/STATE_IDLE/}' -e 's/state    <= STATE_IDLE_9;/state    <= STATE_IDLE_8;/' \
	-e "s/cycles_per_refresh  = 15'd780/cycles_per_refresh  = 15'd890/" -e 's/sdram_vid_req & !cpu_soon/sdram_vid_req/' \
	-e 's/refresh_count > cycles_per_refresh && (!cpu_soon || refresh_count > refresh_overdue)/refresh_count > (cycles_per_refresh<<1)/' $DUT > "$out/up.sv"
[ "$(diff $DUT "$out/up.sv" | grep -c '^>')" = 5 ] || { echo "FAIL upstream's schedule: not five edits"; fail=1; }
# without the gate the CPU must fail that same bound at 7.16 MHz
sed -e 's/sdram_vid_req & !cpu_soon/sdram_vid_req/' -e 's/(!cpu_soon || refresh_count > refresh_overdue)/1/' $DUT > "$out/ng.sv"
{
	for s in 13 11 9 7 5; do for h in 0 40; do n=$((n + 1))
		echo "u$n $out/up.sv P=$P SPEED=$s HIT=$h SEED=$n"
		echo "a$n $DUT P=$P SPEED=$s HIT=$h SEED=$n DC=2300 DI=1200"
		echo "b$n $DUT P=$P SPEED=$s HIT=$h SEED=$n DC=3300 DI=1500"
	done; done
	echo "gu $out/up.sv P=$P SPEED=11"; echo "gg $out/ng.sv P=$P SPEED=11"
	echo "base $DUT P=$P LINES=20"
} > "$out/jobs"
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $DUT > "$out/f$f.sv"; echo "$name" > "$out/f$f.name"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; fi
	echo "f$f $out/f$f.sv P=$P LINES=20" >> "$out/jobs"
done <<'F'
spacing_of_the_de10|/STATE_DLY2:$/{n;s/STATE_DLY3/STATE_IDLE/}
one_state_less|/STATE_DLY3:$/{n;s/STATE_DLY4/STATE_IDLE/}
refresh_time_of_the_de10|s/state    <= STATE_IDLE_9;/state    <= STATE_IDLE_7;/
refresh_rate_of_the_de10|s/refresh_count > cycles_per_refresh && (!cpu_soon || refresh_count > refresh_overdue)/refresh_count > (cycles_per_refresh<<1)/
column_state_skipped|s/STATE_WAIT:  state <= STATE_WAIT1;/STATE_WAIT:  state <= STATE_RW1;/
ready_early|s/if (data_cpu_ready_delay\[2\])/if (data_cpu_ready_delay[3])/
short_power_up|s/sdram_startup_cycles= 15'd23100/sdram_startup_cycles= 15'd12100/
two_init_refreshes|s/refresh_count == startup_refresh_max-115 .*/refresh_count == startup_refresh_max-43 ||/
no_precharge_all|s/command     <= CMD_PRECHARGE;/command     <= CMD_NOP;/
no_auto_precharge|s/{2'b00, 2'b10, sdram_vid_addr/{2'b00, 2'b00, sdram_vid_addr/
wrong_byte|s/{~sdram_cpu_addr\[0\], sdram_cpu_addr\[0\], 2'b10/{sdram_cpu_addr[0], ~sdram_cpu_addr[0], 2'b10/
F
pool
n=0
for s in 13 11 9 7 5; do for h in 0 40; do
	n=$((n + 1))
	for r in a$n b$n; do passed $r || { echo "FAIL $r"; fail=1; }; grep '^PASS\|^FAIL\|^CHIP\|^CPU\|^VIDEO\|rror' "$out/$r.log" | tail -8; done
	u=$(cycles u$n); r=$(cycles b$n)
	if [ -n "$u" ] && [ -n "$r" ] && [ "$r" -ge "$((u - u / 1000))" ]; then echo "ok   speed $s, hits $h %: $r CPU cycles, upstream's schedule $u"
	else echo "FAIL speed $s, hits $h %: ${r:-no} CPU cycles, upstream's schedule ${u:-no}"; fail=1; fi
done; done
u=$(cycles gu); g=$(cycles gg)
if [ -n "$u" ] && [ -n "$g" ] && [ "$g" -lt "$((u - u / 1000))" ]; then echo "ok   control, no gate: $g CPU cycles, upstream's schedule $u"; else echo "FAIL control, no gate: ${g:-no} of ${u:-no} CPU cycles"; fail=1; fi
# the design itself passes at the faults' run length, so a fault's failure is the fault's
passed base && echo "ok   no fault, 20 lines" || { echo "FAIL no fault, 20 lines"; tail -3 "$out/base.log"; fail=1; }
i=0; while [ $i -lt $f ]; do
	i=$((i + 1)); name=$(cat "$out/f$i.name")
	if passed f$i; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f$i.log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|CPU\|VIDEO\|^line\|^FAIL' "$out/f$i.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f$i.log"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: coco3_sdram, $n CPU settings, $f planted faults caught" || { echo "FAILED: coco3_sdram"; exit 1; }
