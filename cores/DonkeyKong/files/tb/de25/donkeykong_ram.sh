#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The changed RAM beside a model of the DE10's (donkeykong_ram_tb.sv), then planted faults.
# usage: tb/de25/donkeykong_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out}/donkeykong_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
run() { # name, the RAM file
	verilator --binary --timing -Wno-fatal --top-module donkeykong_ram_tb --Mdir "$O/$1" -o sim tb/de25/donkeykong_ram_tb.sv \
		tb/de25/donkeykong_dpram_model.sv "$2" de25/rtl/ram_a5.sv > "$O/$1.build" 2>&1 || { grep -m5 '%Error' "$O/$1.build"; echo "FAIL donkeykong_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log"
}
run main de25/rtl/dkong_ram_a5.sv; grep -v '^-' "$O/main.log"; grep -q '^PASS donkeykong_ram' "$O/main.log" || exit 1
fail=0; n=0
while IFS='~' read -r name sedx; do
	sed "$sedx" de25/rtl/dkong_ram_a5.sv > "$O/fault.sv"
	if cmp -s "$O/fault.sv" de25/rtl/dkong_ram_a5.sv; then echo "FAIL fault $name: not applied"; fail=1; continue; fi
	run fault "$O/fault.sv"
	if grep -q '^FAIL donkeykong_ram' "$O/fault.log"; then echo "ok   fault $name: seen"; n=$((n + 1)); else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
no_hold_a~s/assign q_a = took_a ? ra : held_a;/assign q_a = ra;/
gate_b~s/\.wren_b(wren_b \& enable_b),/.wren_b(wren_b),/
gate_a~s/\.wren_a(wren_a \& enable_a),/.wren_a(wren_a),/
EOF2
[ $fail = 0 ] && echo "PASSED: donkeykong_ram, $n planted faults seen" || { echo "FAILED: donkeykong_ram"; exit 1; }
