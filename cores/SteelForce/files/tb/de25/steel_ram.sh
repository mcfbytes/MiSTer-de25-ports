#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs have a DE25 form beside their DE10 texts (steel_ram_tb.sv), with a wrong word where the block RAM leaves
# a read undefined; then planted faults that must fail.
# usage: tb/de25/steel_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/steel_ram; mkdir -p "$O"
F="rtl/steel_dpram8.sv rtl/steel_memory.sv rtl/steel_palette.sv rtl/jteeprom/jt9346.v rtl/hiscore.v"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -DSTEEL_SDP_X -o "$O/de25.sv" $F de25/rtl/credits_rom.sv de25/rtl/steel_sdp.sv
# shellcheck disable=SC2086
iverilog -E -g2012 -DSIMULATION -o "$O/de10.p" $F credits/generated/credits_rom.sv
sed -E 's/\b(steel_(dpram8|memory|palette)|jt9346|jt9346_dual_ram|hiscore|dpram_hs|credits_rom)\b/\1_de10/; s/^ *always @\(posedge clk\) if\(!reset\) assert.*//' "$O/de10.p" > "$O/de10.sv"
run() { iverilog -g2012 -s steel_ram_tb -o "$O/t.vvp" tb/de25/steel_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL steel_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL steel_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the video side's copy not written|s/video_side\(\.clk\(clk\),\.we\(cpu_we\)/video_side(.clk(clk),.we(1'b0)/
work RAM: no way round for the video|s/forward_lanes<=write_lanes;/forward_lanes<=0;/
palette: no way round in the copy|s/forward_lanes<=copying .*;/forward_lanes<=0;/
EEPROM: no way round|s/h1 <= !we1 .*;/h1 <= 0;/
scores: no way round|s/ha <= !we_a .*;/ha <= 0;/
one letter of the credits wrong|s/(320'h0*[1-9a-f]*)([0-8])/\19/
F
[ $fail = 0 ] && echo "steel_ram: PASS" || { echo "steel_ram: FAIL"; exit 1; }
