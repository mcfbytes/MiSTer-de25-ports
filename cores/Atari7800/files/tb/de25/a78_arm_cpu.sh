#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own ARM running made-up programs out of 256 and 512 KB images (tb/de25/a78_arm_cpu_tb.sv), as built for the DE10
# and for this board: no call may be longer here, first time or again, and every result must be the same. Needs Verilator 5.
# usage: tb/de25/a78_arm_cpu.sh [SEEDS]   (default 5)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
command -v verilator >/dev/null || { echo "a78_arm_cpu.sh: needs verilator" >&2; exit 2; }
SRC="rtl/arm7tdmi/arm7tdmi_pkg.sv rtl/arm7tdmi/arm7tdmi_core.sv rtl/arm_host.sv rtl/arm_mapper_controller.sv rtl/arm_mapper_subsystem.sv rtl/ddram.sv tb/de25/a78_arm_cpu_tb.sv"
build() { # DIR FILES...
	d=$1; shift
	verilator --binary --timing -j 1 -O3 --x-initial 0 --no-assert -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -I. -Irtl --top-module tb \
		-Mdir "$O/$d" "$@" > "$O/$d.log" 2>&1 || { grep '%Error' "$O/$d.log" | head; echo "FAILED: a78_arm_cpu, no build"; exit 1; }
}
build cpu10 $SRC rtl/arm_mapper_memory.sv rtl/cart_ram_tdp.sv rtl/cache_ram.v
b25() { build "$1" -DMISTER_DE25 $SRC "$2" de25/rtl/arm_rom_store.sv de25/rtl/sdram_a5.sv de25/rtl/cart_ram_tdp_a5.sv de25/rtl/cache_ram_a5.sv; }
b25 cpu25 rtl/arm_mapper_memory.sv
f=0
judge() { # NAME DE25-DIR KB KIND SEEDS: 0 if every call is as short and has the same result
	: > "$O/cpu.0"; : > "$O/cpu.3000000"; bad=0
	for seed in $(seq 1 "$5"); do
		"$O/$2/Vtb" +LAT=457000 +STALL=3000000 +KB=$3 +KIND=$4 +seed=$seed > "$O/cpu25.out"; grep -q '^END bad 0 ' "$O/cpu25.out" || bad=1
		for st in 0 3000000; do
			"$O/cpu10/Vtb" +LAT=172000 +STALL=$st +KB=$3 +KIND=$4 +seed=$seed > "$O/cpu10.out"; grep -q '^END bad 0 ' "$O/cpu10.out" || bad=1
			grep '^RESULT' "$O/cpu10.out" > "$O/cpu.r10" || bad=1; grep '^RESULT' "$O/cpu25.out" > "$O/cpu.r25" || bad=1; cmp -s "$O/cpu.r10" "$O/cpu.r25" || bad=1
			grep '^CALL' "$O/cpu10.out" > "$O/cpu.c10" || bad=1; grep '^CALL' "$O/cpu25.out" > "$O/cpu.c25" || bad=1; paste "$O/cpu.c10" "$O/cpu.c25" >> "$O/cpu.$st"
		done
	done
	for st in 0 3000000; do awk -v name="$1$([ $st = 0 ] || echo ", stalls on both")" -v bad=$bad '
		{ k=$2; n[k]++; a[k]+=$3; b[k]+=$6; r=$6/$3; if (r>m[k]) m[k]=r; if ($6>$3) l++ }
		END { ok = !bad && !l && n[0]>0; printf "%s %-62s first time %3d calls, %.3f of the DE10 time, longest ratio %.3f; again %.3f, %.3f; longer %d%s\n",
			ok?"ok  ":"FAIL", name, n[0], b[0]/a[0], m[0], b[1]/a[1], m[1], l, bad?", A RESULT DIFFERS":""; exit !ok }' "$O/cpu.$st" || bad=1; done
	return $bad
}
N=${1:-5}
for kb in 256 512; do
	k=0; for name in "records, three words in any order" "LDMIA of four words" "a word, then the one before" "loops over tables" "hardly anything but jumps" \
		"a word, then the farthest" "all mixed" "loops down records, two words" "loops down records, a word and the farthest"; do
		judge "$kb KB, $name" cpu25 $kb $k "$N" || f=1; k=$((k + 1)); done
done
# paused and let go over and over: the results only
for seed in 1 2 3; do
	for d in cpu10 cpu25; do "$O/$d/Vtb" +KB=512 +KIND=6 +PAUSE=1 +seed=$seed | grep '^RESULT\|^END bad 0' | sed 's/^END.*/END/' > "$O/cpu.p$d"; done
	if grep -q '^END' "$O/cpu.pcpu25" && cmp -s "$O/cpu.pcpu10" "$O/cpu.pcpu25"; then echo "ok   paused and let go, seed $seed: the same results"
	else echo "FAIL paused and let go, seed $seed"; f=1; fi
done
plant() { # NAME SED KIND
	sed "$2" rtl/arm_mapper_memory.sv > "$O/arm_bad.sv"
	if cmp -s "$O/arm_bad.sv" rtl/arm_mapper_memory.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	b25 cpu25_bad "$O/arm_bad.sv"
	if judge "$1" cpu25_bad 512 $3 1 > /dev/null; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "a fetch before its word is here" 's/line_match \&\& fetch_have\[mem_addr\[4:2\]\]/line_match/' 6
plant "the order of the words not learned" "s/store_for_arm \&\& !req_fetch ? data_ord/1'b0 ? data_ord/" 8
[ $f = 0 ] && echo "PASSED: a78_arm_cpu" || { echo "FAILED: a78_arm_cpu"; exit 1; }
