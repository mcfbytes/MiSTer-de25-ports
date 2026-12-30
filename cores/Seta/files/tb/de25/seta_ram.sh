#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The memories with a DE25 form beside their DE10 texts, and the ROM loader's DDR port (seta_ram_tb.sv); then planted faults that must fail.
# usage: tb/de25/seta_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/seta_ram; mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/seta_prot_pairlove.sv de25/rtl/seta_ram_tap.sv de25/rtl/seta_ldr_ddr.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/seta_prot_pairlove.sv
sed -E 's/\bmodule seta_prot_pairlove\b/module seta_prot_pairlove_de10/' "$O/de10.p" > "$O/de10.sv"
# this iverilog knows no "wire logic"
sed -i -E 's/\b(input|output) +wire logic\b/\1 wire/' "$O/de25.sv"
run() { iverilog -g2012 -s seta_ram_tb -o "$O/t.vvp" tb/de25/seta_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL seta_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL seta_ram' "$O/t.log"; then echo "ok   fault $n: $(head -1 "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
pairlove: a read does not revert the cell|s/!s1_we \? old_q/!s1_we ? cur_q/
pairlove: the old word not saved|s/if \(s1_req \&\& s1_we\) old/if (0) old/
pairlove: byte writes whole|s/s1_uds \? s1_wdata/1'b1 ? s1_wdata/
tap: the high bytes' strobe|s/if \(we_hi \&\& hit\)/if (we_lo \&\& hit)/
tap: a word beside its place|s/ofs = wa - BASE/ofs = wa - BASE - 1/
loader: the port taken from a held write|s/\&\& !\(other_we \&\& DDRAM_BUSY\)//
loader: BUSY not looked at|s/if \(DDRAM_RD \&\& !DDRAM_BUSY\)/if (DDRAM_RD)/
F
[ $fail = 0 ] && echo "seta_ram: PASS" || { echo "seta_ram: FAIL"; exit 1; }
