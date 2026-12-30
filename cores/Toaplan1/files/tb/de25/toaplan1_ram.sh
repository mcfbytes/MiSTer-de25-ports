#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/dual_port_ram_a5.sv beside a model of the DE10's altsyncram (toaplan1_ram_tb.sv); then planted faults that must fail.
# usage: tb/de25/toaplan1_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/toaplan1_ram; mkdir -p "$O"
# the framework's RAM core alone (the file's other modules need Altera's primitives)
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/tdp.sv"
run() { iverilog -g2012 -s toaplan1_ram_tb -o "$O/t.vvp" tb/de25/toaplan1_ram_tb.sv "$1" "$O/tdp.sv" > "$O/t.err" 2>&1 || { cat "$O/t.err"; exit 1; }
	timeout 600 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run de25/rtl/dual_port_ram_a5.sv; grep -v finish "$O/t.log"; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" de25/rtl/dual_port_ram_a5.sv > "$O/f.sv"; cmp -s de25/rtl/dual_port_ram_a5.sv "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL toaplan1_ram' "$O/t.log"; then echo "ok   fault $n"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
q not held, port a|s/q_a = ea \? ra : ha/q_a = ra/
a write without its enable|s/wren_b & cen_b/wren_b/
F
[ $fail = 0 ] && echo "toaplan1_ram: PASS" || { echo "toaplan1_ram: FAIL"; exit 1; }
