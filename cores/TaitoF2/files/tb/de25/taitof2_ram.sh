#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAMs of rtl/ram.sv in their DE25 form beside the DE10 text's behavioural model (taito_ram_tb.sv), and planted faults.
# usage: tb/de25/taitof2_ram.sh   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/taito_ram
mkdir -p "$O"
# the three RAM modules only: the rest of the file needs the savestate interface
cut_ram() { sed -n '/^module dualport_ram_unreg #(/,$p' "$1"; }
cut_ram rtl/ram.sv > "$O/ram.sv"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" "$O/ram.sv"
iverilog -E -g2012 -DVERILATOR -o "$O/de10.p" "$O/ram.sv"
sed -E 's/^module (dualport_ram_unreg|singleport_ram|m68k_ram)\b/module \1_de10/; s/ \/\* verilator public_flat \*\///' "$O/de10.p" > "$O/de10.sv"
# the model names q_reg before it declares it, which Icarus refuses
sed -i '/^assign q = q_reg;/d; s/^reg \[WIDTH-1:0\] q_reg;/&\nassign q = q_reg;/' "$O/de10.sv"
run() {   # NAME DE25
	iverilog -g2012 -s taito_ram_tb -o "$O/$1.vvp" de25/rtl/ram_a5.sv "$2" "$O/de10.sv" tb/de25/taito_ram_tb.sv > "$O/$1.err" 2>&1 ||
		{ head -20 "$O/$1.err"; echo "FAIL taito_ram: $1 does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
run main "$O/de25.sv"
cat "$O/main.log"; grep -q '^PASS' "$O/main.log" || fail=1
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2)"; fi
}
fault swap  "the 68000's bytes crossed"            's/ram_l\[address\] <= data\[7:0\]/ram_l[address] <= data[15:8]/'
fault wren  "port B of the dual-port never writes" 's/\.wren_b\(wren_b\)/.wren_b(1'"'"'b0)/'
fault late  "the single port answers a clock late" 's/assign q = q_reg;/reg [WIDTH-1:0] late; always @(posedge clock) late <= q_reg; assign q = late;/'
[ $fail = 0 ] && echo "taito_ram: PASS" || { echo "taito_ram: FAIL"; exit 1; }
