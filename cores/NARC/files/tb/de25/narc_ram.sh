#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The frame buffer (smashtv_vram_array of rtl/smashtv_vram.sv on de25/rtl/a5_slot_ram.sv) and the palette (rtl/dpram_tdp.sv) in their
# DE25 forms against what upstream's altsyncram does (narc_ram_tb.sv), with few rows so that the ports meet often, then planted faults.
# The full size is elaborated by narc_top.sh.
# usage: tb/de25/narc_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/narc_ram; mkdir -p "$O"; fail=0
sed -n '/^module smashtv_vram_array/,/^endmodule/p' rtl/smashtv_vram.sv > "$O/array.sv"
run() {   # NAME SLOT_RAM [PARAM] [PALETTE]
	iverilog -g2012 -DMISTER_DE25 ${3:+-Pnarc_ram_tb.$3} -s narc_ram_tb -o "$O/$1.vvp" tb/de25/narc_ram_tb.sv "$O/array.sv" "${4:-rtl/dpram_tdp.sv}" "$2" > "$O/$1.err" 2>&1 ||
		{ head "$O/$1.err"; echo "FAIL narc_ram: $1 does not compile"; exit 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
	grep -q 'narc_ram' "$O/$1.log" || { echo "FAIL narc_ram: $1 did not run"; fail=1; }
}
F=de25/rtl/a5_slot_ram.sv
for w in 4 6 9; do run "aw$w" $F AW=$w; sed "s/^/$((1 << w)) rows: /" "$O/aw$w.log" | grep -v finish; grep -q '^PASS' "$O/aw$w.log" || fail=1; done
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
sed 's/q_a = wa ? da : ra/q_a = ra/' rtl/dpram_tdp.sv > "$O/pal.sv"; run pal $F N=20000 "$O/pal.sv"
if grep -q '^FAIL port pal' "$O/pal.log"; then echo "ok   fault pal (the palette's port A reads the old word at its own write)"; else echo 'FAIL fault pal was not seen'; fail=1; fi
[ $fail = 0 ] && echo "narc_ram: PASS" || { echo "narc_ram: FAIL"; exit 1; }
