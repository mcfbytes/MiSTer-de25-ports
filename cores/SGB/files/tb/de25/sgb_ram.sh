#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sgb_ram_a5.* against plain arrays, in the shapes the core uses (sgb_ram_tb.sv), the boot ROM's 16-bit download
# (sgb_boot_tb.vhd), then planted faults. The Game Boy's gated RAMs: tb/de25/sgb_gb.sh.   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sgb_ram; mkdir -p "$O/ghdl"
fails=0; nf=0
run() { iverilog -g2012 -DSGB_A5_RDW_X -s sgb_ram_tb -o "$O/$1.vvp" "$2" tb/de25/sgb_ram_tb.sv && vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1; grep -q '^PASS' "$O/$1.log"; }
if run good de25/rtl/sgb_ram_a5.sv; then echo "ok   cores:"; else echo "FAIL cores:"; fails=1; fi
sed 's/^/       /' "$O/good.log"
{ ghdl -a --std=08 -frelaxed --workdir="$O/ghdl" de25/rtl/sgb_ram_a5.vhd tb/de25/sgb_boot_tb.vhd &&
	ghdl --elab-run --std=08 -frelaxed --workdir="$O/ghdl" -o "$O/ghdl/boot" sgb_boot_tb; } > "$O/boot.log" 2>&1 || :
if grep -q 'PASS' "$O/boot.log"; then echo "ok   $(grep -o 'boot ROM after.*' "$O/boot.log")"; else echo "FAIL boot ROM"; head -n 5 "$O/boot.log"; fails=$((fails + 1)); fi
while IFS='|' read -r name expr; do
	nf=$((nf + 1)); sed "$expr" de25/rtl/sgb_ram_a5.sv > "$O/f_$name.sv"
	if cmp -s de25/rtl/sgb_ram_a5.sv "$O/f_$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1))
	elif run "f_$name" "$O/f_$name.sv"; then echo "FAIL fault $name: not caught"; fails=$((fails + 1))
	elif grep -q '^FAIL' "$O/f_$name.log"; then echo "ok   fault $name: caught"
	else echo "FAIL fault $name: does not run"; fails=$((fails + 1)); fi
done <<'F'
lane_order|s/lane == k)/lane == R-1-k)/
late_lane|s/qa_lanes\[lane_q/qa_lanes[lane/
no_old|s/^if (OLD == 0) begin : g_dc/if (1) begin : g_dc/
no_own_new|s/^assign q_b = sb ? fb : qb_raw/assign q_b = qb_raw/
F
[ $fails -eq 0 ] && echo "PASSED: sgb_ram, $nf planted faults caught" || { echo "FAILED: sgb_ram ($fails)"; exit 1; }
