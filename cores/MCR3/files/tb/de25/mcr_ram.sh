#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/mcr_ram_a5.sv (with ram_a5.sv's a5_tdp) beside the DE10's dpram (mcr_ram_tb.sv), then planted faults that must fail.
# usage: tb/de25/mcr_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr_ram; mkdir -p "$O"
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/tdp.sv"
run() { iverilog -g2012 -s mcr_ram_tb -o "$O/t.vvp" tb/de25/mcr_ram_tb.sv tb/de25/dpram_de10.sv "$O/tdp.sv" "$1" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL mcr_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run de25/rtl/mcr_ram_a5.sv; grep -E '^(PASS|FAIL)' "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" de25/rtl/mcr_ram_a5.sv > "$O/f.sv"; cmp -s de25/rtl/mcr_ram_a5.sv "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL: mcr_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
port b writes at once|s/assign wb = we_r;/assign wb = we_b;/;s/assign ab = we_r \? addr_r : addr_b;/assign ab = addr_b;/;s/assign db = d_r;/assign db = d_b;/
port a gets the old word|s/assign q_a = hit_a \? new_b : ra;/assign q_a = ra;/
port b gets the old word|s/assign q_b = hit_b \? new_a : rb;/assign q_b = rb;/
F
[ $fail = 0 ] && echo "mcr_ram: PASS" || { echo "mcr_ram: FAIL"; exit 1; }
