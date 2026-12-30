#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25 forms of dpram_hs, hiscore and suna8_sprite_ram beside their DE10 texts (suna8_ram_tb.sv), with X where the
# block RAM leaves a read undefined; then planted faults that must fail.
# usage: tb/de25/suna8_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/suna8_ram; mkdir -p "$O"
F="third_party/hiscore/hiscore.v rtl/suna8_sprite_ram.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -o "$O/n.p" $F
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$O/o.p" $F
sed -E 's/\b(dpram_hs|suna8_sprite_ram)\b/\1_de10/; s/^module hiscore *$/module hiscore_de10/
/^reg[[:space:]]*\[24:0\][[:space:]]*ram_addr;/d; s/^assign ram_address = /reg [24:0] ram_addr; &/' "$O/o.p" > "$O/de10.sv"   # declared before use, for Icarus
# what no_rw_check gives on a read of the word written on the same edge
sed -E "s/else ra <= ram\[addr_a\];/else ra <= (we_b \&\& addr_a == addr_b) ? {dWidth{1'bx}} : ram[addr_a];/
s/else rb <= ram\[addr_b\];/else rb <= (we_a \&\& addr_a == addr_b) ? {dWidth{1'bx}} : ram[addr_b];/
s/cpu_mem_q <= sprite_ram\[cpu_rd_addr\[14:0\]\];/cpu_mem_q <= (wr_en \&\& wr_addr[14:0] == cpu_rd_addr[14:0]) ? 8'hxx : sprite_ram[cpu_rd_addr[14:0]];/
s/renderer_mem_q <= sprite_ram_r\[renderer_port_addr\];/renderer_mem_q <= (wr_en \&\& wr_addr[14:0] == renderer_port_addr) ? 8'hxx : sprite_ram_r[renderer_port_addr];/" "$O/n.p" > "$O/de25.sv"
[ "$(grep -c "'hxx\|'bx}" "$O/de25.sv")" = 4 ] || { echo "FAIL suna8_ram: the X edits did not all match"; exit 1; }
run() { iverilog -g2012 -s suna8_ram_tb -o "$O/t.vvp" tb/de25/suna8_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { cat "$O/t.err"; exit 1; }
	timeout 600 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log"; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL suna8_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
no way round, port b|s/q_b = hb \? fb : rb/q_b = rb/
no way round, port a|s/q_a = ha \? fa : ra/q_a = ra/
the renderer's copy not written|s/sprite_ram_r\[wr_addr\[14:0\]\] <= wr_data;/;/
F
[ $fail = 0 ] && echo "suna8_ram: PASS" || { echo "suna8_ram: FAIL"; exit 1; }
