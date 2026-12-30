#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs have a DE25 form beside their DE10 texts (thunderjaws_ram_tb.sv), with X where the block RAM
# leaves a read undefined; then planted faults that must fail.
# usage: tb/de25/thunderjaws_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/thunderjaws_ram; mkdir -p "$O"
F="rtl/video/thunderjaws_snapshot_ram.sv rtl/thunderjaws_video_ram_packed.sv rtl/thunderjaws_palette_ram.sv rtl/thunderjaws_shared_ram.sv
	rtl/thunderjaws_eeprom.sv rtl/framework/thunderjaws_gamma.sv rtl/framework/hiscore.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -DTJ_SDP_X -o "$O/de25.sv" $F de25/rtl/thunderjaws_sdp.sv
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$O/de10.p" $F
sed -E 's/\b(thunderjaws_(snapshot_ram|snapshot_tdp|video_ram_packed|vram_column_byte|palette_ram|shared_ram|eeprom|gamma)|dpram_hs)\b/\1_de10/; s/^module hiscore\b/module hiscore_de10/' "$O/de10.p" > "$O/de10.sv"
run() { iverilog -g2012 -s thunderjaws_ram_tb -o "$O/t.vvp" tb/de25/thunderjaws_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL thunderjaws_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log"; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL thunderjaws_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the new bytes not merged|s/a_write_data\(committed\)/a_write_data(write_data)/
no way round for the live word|s/live_forward<=.*;/live_forward<=0;/
the second reader's copy not written|s/thunderjaws_sdp (.*) aux_hi_ram\(.clk\(clk_sys\),.we\(hi_write\)/thunderjaws_sdp \1 aux_hi_ram(.clk(clk_sys),.we(1'b0)/
shared RAM: a write shows the last word|s/shown<=request_read;/shown<=1;/
the EEPROM's dump reads an undefined word|s/\.CHECK\(1\)/.CHECK(0)/
gamma: no way round|s/^   forwarded<=/   forwarded<=0 \& /
F
[ $fail = 0 ] && echo "thunderjaws_ram: PASS" || { echo "thunderjaws_ram: FAIL"; exit 1; }
