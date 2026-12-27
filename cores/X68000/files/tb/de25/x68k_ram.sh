#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/x68k_ram_a5.sv's half-rate ports against plain two-clock memories (x68k_ram_tb.sv), then planted faults.
# usage: tb/de25/x68k_ram.sh [CLOCKS]   (default 200000)   needs iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-200000}
O=${DE25_TB_OUT:-tb/out/de25}/x68k_ram; mkdir -p "$O"
command -v iverilog >/dev/null || { echo "x68k_ram.sh: needs iverilog" >&2; exit 2; }
run() {   # NAME DUT SEED CLOCKS
	iverilog -g2012 -Px68k_ram_tb.SEED="$3" -Px68k_ram_tb.N="$4" -s x68k_ram_tb -o "$O/$1.vvp" tb/de25/x68k_ram_tb.sv "$2" \
		de25/rtl/ram_a5.sv > "$O/$1.err" 2>&1 || { cat "$O/$1.err"; echo "FAIL x68k_ram: $1 does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
for s in 1 2; do
	run "s$s" de25/rtl/x68k_ram_a5.sv $s "$N"
	grep -v 'finish called' "$O/s$s.log"; grep -q '^PASS' "$O/s$s.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" de25/rtl/x68k_ram_a5.sv > "$O/$1.sv"
	cmp -s de25/rtl/x68k_ram_a5.sv "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" 1 8000
	if w=$(grep -m1 -E 'expected' "$O/$1.log"); then echo "ok   fault $1 ($2): $w"; else echo "FAIL fault $1 ($2) was not seen: $(grep -v 'finish called' "$O/$1.log" | tail -1)"; fail=1; fi
}
fault phase "the phase flag inverted"        's/x68k_ph_tg ^ x68k_ph_q;/~(x68k_ph_tg ^ x68k_ph_q);/'
fault hold  "port h's address not held"      's/ph ? addr_h : half_a/addr_h/'
fault twice "port h writes at both edges"    's/we_h & ph)/we_h)/'
fault part  "a nibble write clears the other" 's/half_d\[3:0\] : q_h\[3:0\]/half_d[3:0] : 4'"'"'d0/'
[ $fail = 0 ] && echo "PASSED: x68k_ram" || { echo "FAILED: x68k_ram"; exit 1; }
