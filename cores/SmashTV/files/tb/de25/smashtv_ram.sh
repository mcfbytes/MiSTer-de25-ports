#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The frame buffer's RAM (rtl/dpram_tdp.sv, DE25 form, on de25/rtl/a5_slot_ram.sv) against what upstream's altsyncram does
# (smashtv_ram_tb.sv), at 64 words so that the ports meet often, then planted faults. The full size is elaborated by smashtv_top.sh.
# usage: tb/de25/smashtv_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/smashtv_ram; mkdir -p "$O"; fail=0
run() {   # NAME SLOT_RAM [PARAM]
	iverilog -g2012 -DMISTER_DE25 ${3:+-Psmashtv_ram_tb.$3} -s smashtv_ram_tb -o "$O/$1.vvp" tb/de25/smashtv_ram_tb.sv rtl/dpram_tdp.sv "$2" > "$O/$1.err" 2>&1 ||
		{ head "$O/$1.err"; echo "FAIL smashtv_ram: $1 does not compile"; exit 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
	grep -q 'smashtv_ram' "$O/$1.log" || { echo "FAIL smashtv_ram: $1 did not run"; fail=1; }
}
F=de25/rtl/a5_slot_ram.sv
for w in 4 6 9; do run "aw$w" $F AW=$w; sed "s/^/$((1 << w)) words: /" "$O/aw$w.log" | grep -v finish; grep -q '^PASS' "$O/aw$w.log" || fail=1; done
fault() {   # NAME WHAT SED
	sed -E "$3" $F > "$O/$1.sv"
	cmp -s $F "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=20000
	if grep -q '^FAIL port' "$O/$1.log"; then echo "ok   fault $1 ($2)"; else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault old   "B reads A's write of the same clock" "s/: mq\[g\*W \+: W\];/: (same \&\& aw[g]) ? ad[g*W +: W] : mq[g*W +: W];/"
fault own   "a port reads the old word at its own write" 's/qa <= na;/qa <= mq;/'
fault merge "B's row takes A's lanes from the old row" 's/ : same \? wa_row\[i\*W \+: W\]//'
fault lost  "B's writes lost" 's/ \| \(slot4 & \|bw\)//'
fault slot  "A's row read in the wrong slot" 's/ra = slot1 \?/ra = slot2 ?/'
[ $fail = 0 ] && echo "smashtv_ram: PASS" || { echo "smashtv_ram: FAIL"; exit 1; }
