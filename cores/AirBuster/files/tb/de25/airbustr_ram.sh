#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs have a DE25 form beside their DE10 texts (airbustr_ram_tb.sv), and this board's copy of screen_rotate; then planted faults that must fail. usage: tb/de25/airbustr_ram.sh   needs verilator and iverilog (as a preprocessor); env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/airbustr_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
F="rtl/airbustr_memory.sv rtl/airbustr_calc1.sv rtl/hiscore_vendor/hiscore.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" $F de25/rtl/airbustr_screen_rotate.v de25/rtl/credits_rom.sv
# shellcheck disable=SC2086
iverilog -E -g2012 -DSIMULATION -o "$O/de10.p" $F rtl/video_vendor/screen_rotate.v credits/generated/credits_rom.sv
sed -E 's/\b(airbustr_(memory|calc1|screen_rotate)|hiscore|dpram_hs|credits_rom)\b([^.]|$)/\1_de10\3/g' "$O/de10.p" > "$O/de10.sv"
run() { verilator --binary --timing -j 4 -O2 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-TIMESCALEMOD --timescale 1ns/1ps \
		--top-module airbustr_ram_tb --Mdir "$O/v" -o sim tb/de25/airbustr_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { grep -m9 Error "$O/t.err"; echo "FAIL airbustr_ram: does not compile"; exit 1; }
	timeout 900 "$O/v/sim" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL airbustr_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the renderer's copy of the palette not written|s/if \(bank_we\[PAL_LO\]\) pal_lo_v.*/;/
the CPU's copy of the sprites not cleared|s/objects_cpu\[obj_waddr\] <= obj_wdata/if (!clear_objects) objects_cpu[obj_waddr] <= obj_wdata/
the turned picture: one line off|s/vsz-12'd2/vsz-12'd1/
the turned picture: the stock buffer change|s/FB_VBL & l_new/FB_VBL/; s/o_fb <= l_fb;/o_fb <= buf_next(i_fb,o_fb);/
scores: no way round|s/ha <= !we_a .*;/ha <= 0;/
one letter of the credits wrong|s/(320'h0*[1-9a-f]*)([0-8])/\19/
F
[ $fail = 0 ] && echo "airbustr_ram: PASS" || { echo "airbustr_ram: FAIL"; exit 1; }
