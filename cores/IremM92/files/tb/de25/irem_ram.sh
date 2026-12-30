#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The changed RAMs, DE25 text beside what the DE10 builds (irem_ram_tb.sv), then planted faults that must each be seen.
# usage: tb/de25/irem_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irem_ram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/dp25.sv" rtl/dpramv.sv
iverilog -E -g2012 -DMISTER_DE25 -o "$O/obj.sv" rtl/objram.sv
iverilog -E -g2012 -o "$O/dp10.sv" rtl/dpramv.sv
tr -d '\r' < "$O/dp10.sv" | sed -n '/^module dualport_ram #/,/^endmodule/p' | sed 's/^module dualport_ram #/module dualport_ram_de10 #/' > "$O/de10.sv"
cat "$O/dp25.sv" "$O/obj.sv" | tr -d '\r' > "$O/de25.sv"
run() {   # NAME DE25FILE
	iverilog -g2012 -s irem_ram_tb -o "$O/$1.vvp" de25/rtl/ram_a5.sv "$2" "$O/de10.sv" tb/de25/irem_ram_tb.sv > "$O/$1.err" 2>&1 \
		|| { head -20 "$O/$1.err"; echo "FAIL irem_ram: $1 does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
run same "$O/de25.sv"
tail -3 "$O/same.log"
grep -q '^PASS' "$O/same.log" || fail=1
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv"
	if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1 ($2)"; else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault late  "no output register on singleport_ram"  "s/q  <= q0;/q  <= ram[address];/"
fault lane  "objram writes every lane"              "s/we && col == i/we/"
fault dual  "port B never written"                  "s/\.wren_b\(wren_b\)/.wren_b(1'b0)/"
[ $fail = 0 ] && echo "irem_ram: PASS" || { echo "irem_ram: FAIL"; exit 1; }
