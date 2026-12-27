#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The ARM60 as the DE25 build has it (register file in p3do_dpram, no latch in the shifter's control) in lockstep with
# upstream's text and its register file for simulators (p3do_arm_tb.sv). Then each planted fault must fail.
# usage: tb/de25/p3do_arm.sh [BUS_CYCLES]   needs verilator 5; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-1000000}
O=$(mktemp -d "${TMPDIR:-/tmp}/p3do_arm.XXXXXX"); trap 'rm -rf "$O"' EXIT
# upstream's side: the same files with the DE25 text shut off, under other module names; read last, as they define SIM
for f in ARM6_RB ARM6_CORE; do
	sed "s/MISTER_DE25/P3DO_NEVER_SET/; s/^module $f\\b/module ${f}_UP/; s/ARM6_RB RB/ARM6_RB_UP RB/" rtl/ARM6/$f.sv |
		sed '/GR_UND\[16\]; $/{n;/GR_R15;/d}' > "$O/$f.up.sv"      # SIM declares GR_R15 twice
done
run() {   # NAME CORE RB N
	verilator --binary --timing -DMISTER_DE25 -Wno-fatal -Wno-lint -Wno-UNOPTFLAT --converge-limit 1000 -GN="$4" --top-module p3do_arm_tb \
		--Mdir "$O/$1" -o sim rtl/ARM6/ARM6_pkg.sv tb/de25/p3do_arm_tb.sv de25/rtl/p3do_ram_a5.sv "$3" "$2" \
		"$O/ARM6_RB.up.sv" "$O/ARM6_CORE.up.sv" > "$O/$1.log" 2>&1 ||
		{ tail -30 "$O/$1.log"; echo "FAIL p3do_arm: $1 does not compile"; exit 1; }
	timeout 7000 "$O/$1/sim" > "$O/$1.out" 2>&1 || true
}
C=rtl/ARM6/ARM6_CORE.sv; R=rtl/ARM6/ARM6_RB.sv
fail=0
run base $C $R "$N"; grep '^PASS\|^FAIL' "$O/base.out" | tail -6; grep -q '^PASS' "$O/base.out" || fail=1
run short $C $R 50000; grep -q '^PASS' "$O/short.out" || { echo "FAIL the faults' run length does not pass unfaulted"; fail=1; }
fault() {   # NAME WHAT FILE SED
	sed "$4" "$3" > "$O/$1.sv"
	cmp -s "$O/$1.sv" "$3" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	if [ "$3" = $C ]; then run "$1" "$O/$1.sv" $R 50000; else run "$1" $C "$O/$1.sv" 50000; fi
	m=$(grep -m1 '^FAIL cycle' "$O/$1.out" | cut -c1-120 || true)
	if [ -z "$m" ]; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2): $m"; fi
}
fault svc   "the supervisor's registers written in FIQ mode"  $R 's/W_D,SVC_SEL &/W_D,FIQ_SEL \&/'
fault fiq   "port B reads the user's R8 to R14 in FIQ mode"   $R 's/? RB_FIQ_B_Q :/? RB_USR_B_Q :/'
fault shift "LSR #0 taken for no shift: a wrong carry"        $C 's/SHIFT_ZERO = ~|EX_IC\[11:7\] & ~|EX_IC\[6:5\];/SHIFT_ZERO = ~|EX_IC[11:7];/'
[ $fail = 0 ] && echo "p3do_arm: PASS" || { echo "p3do_arm: FAIL"; exit 1; }
