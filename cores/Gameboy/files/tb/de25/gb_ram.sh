#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/gb_ram_a5.sv in lockstep with a model of the DE10's altsyncram (gb_ram_tb.sv), once as built and once with
# the array's undefined reads made X (GB_A5_RDW_X: the forwarding must cover them); the .mif files it names; then faults.
# usage: tb/de25/gb_ram.sh   (needs Icarus Verilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gb_ram
mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -B -I tb/de25/gb_mif.py "$O"
arm() { # NAME FILE DEFS...
	n=$1 f=$2; shift 2
	iverilog -g2012 "$@" -s gb_ram_tb -o "$O/$n.vvp" tb/de25/gb_ram_tb.sv "$f" > "$O/$n.cc" 2>&1 || { cat "$O/$n.cc"; return 1; }
	(cd "$O" && vvp -n "$n.vvp") > "$O/$n.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$n.log"
}
S=de25/rtl/gb_ram_a5.sv; fails=0
for d in A5_PLAIN GB_A5_RDW_X; do
	if arm $d $S -D$d; then echo "ok   $d: $(grep compares "$O/$d.log")"; else echo "FAIL $d"; tail -12 "$O/$d.log"; fails=$((fails + 1)); fi
done
nf=0
while IFS='|' read -r name expr; do
	nf=$((nf + 1)); sed "$expr" $S > "$O/f.sv"
	if cmp -s $S "$O/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if arm "fault_$name" "$O/f.sv" -DGB_A5_RDW_X; then echo "FAIL fault $name: not caught"; fails=$((fails + 1))
	elif grep -q '^FAIL' "$O/fault_$name.log"; then echo "ok   fault $name: caught"; else echo "FAIL fault $name: did not run"; fails=$((fails + 1)); fi
done <<'F'
no_hold|s/^assign q_a = ce_q ? q : hold;/assign q_a = q;/
no_ce|s/wren_a & ce_a/wren_a/
no_forward|s/^assign q_b = sb ? fb : qb_raw;/assign q_b = qb_raw;/
high_first|s/{address_b, 1'b0}\] <= hi_we ? hi_d : data_b\[7:0\]/{address_b, 1'b1}] <= hi_we ? hi_d : data_b[7:0]/;s/{hi_a, 1'b1}/{hi_a, 1'b0}/
F
[ $fails -eq 0 ] && echo "PASSED: gb_ram, $nf planted faults caught" || { echo "FAILED: gb_ram ($fails)"; exit 1; }
