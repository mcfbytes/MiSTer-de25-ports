#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The memories with a DE25 form beside their DE10 texts, and the ROM loader's DDR port (setadowntown_ram_tb.sv); then planted faults that must fail.
# usage: tb/de25/setadowntown_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/setadowntown_ram; mkdir -p "$O"
sed -n "/^module downtown_shared_ram/,/^endmodule/p" rtl/downtown/downtown_sub.sv > "$O/shr.sv"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" "$O/shr.sv" de25/rtl/dt_shared_ram.sv de25/rtl/seta_ldr_ddr.sv
iverilog -E -g2012 -o "$O/de10.p" "$O/shr.sv"
sed -E 's/\bmodule downtown_shared_ram\b/module downtown_shared_ram_de10/' "$O/de10.p" > "$O/de10.sv"
# this iverilog knows no "wire logic"
sed -i -E 's/\b(input|output) +wire logic\b/\1 wire/' "$O/de25.sv"
run() { iverilog -g2012 -s setadowntown_ram_tb -o "$O/t.vvp" tb/de25/setadowntown_ram_tb.sv "$1" "$O/de10.sv" tb/de25/setadowntown_altera.sv > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL setadowntown_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL setadowntown_ram' "$O/t.log"; then echo "ok   fault $n: $(head -1 "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
shared: B's word dropped when both write|s/: both;/: 1'b0;/
shared: the waiting word not read|s/\(p_v \&\& p_a == b_addr\)/1'b0/
shared: a write under the waiting one lost|s/p_v \? \(a_w \|\| b_we\)/p_v ? 1'b0/
shared: A wins a write to one place|s/a_we \&\& !\(b_we \&\& a_addr == b_addr\)/a_we/
shared: the copies differ|s/mb\[wa\] <= wd/if (!p_v) mb[wa] <= wd/
loader: the port taken from a held write|s/\&\& !\(other_we \&\& DDRAM_BUSY\)//
loader: BUSY not looked at|s/if \(DDRAM_RD \&\& !DDRAM_BUSY\)/if (DDRAM_RD)/
F
[ $fail = 0 ] && echo "setadowntown_ram: PASS" || { echo "setadowntown_ram: FAIL"; exit 1; }
