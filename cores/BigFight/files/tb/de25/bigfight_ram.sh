#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs have a DE25 form beside their DE10 texts (bigfight_ram_tb.sv), with a wrong word where the block RAM leaves
# a read undefined; then planted faults that must fail. That no user looks at such a word is bigfight_emu.sh's part.
# usage: tb/de25/bigfight_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/bigfight_ram; mkdir -p "$O"
# the RAM modules alone, out of their files
cut_() { sed 's/\r$//' "$1" | awk -v m="$2" '$0 ~ "^module " m "([^a-zA-Z0-9_]|$)" {on=1} on {print} on && /^endmodule/ {exit}'; }
{ cut_ rtl/bigfight_work_ram.sv bigfight_work_ram_plane; cut_ rtl/bigfight_tile_scanline.sv bigfight_tile_packed_ram
  cut_ rtl/bigfight_sprite_scanline.sv bigfight_sprite_packed_ram; cut_ rtl/bigfight_mlab_dp.sv bigfight_mlab_dp
  cut_ rtl/bigfight_hiscore.v dpram_hs; cut_ rtl/bigfight_hiscore.v bigfight_hs_dump_ram; } > "$O/rams.sv"
[ "$(grep -c ^endmodule "$O/rams.sv")" = 6 ] || { echo "FAIL bigfight_ram: a module was not found"; exit 1; }
iverilog -E -g2012 -DMISTER_DE25 -DBIGFIGHT_RAM_X -o "$O/de25.sv" "$O/rams.sv" de25/rtl/bigfight_ram_a5.sv
iverilog -E -g2012 -o "$O/de10.p" "$O/rams.sv"
sed -E 's/^module (\w+)/module \1_de10/' "$O/de10.p" > "$O/de10.sv"
run() { iverilog -g2012 -s bigfight_ram_tb -o "$O/t.vvp" tb/de25/bigfight_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL bigfight_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL bigfight_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
port A's read enable not looked at|s/ea <= are;/ea <= 1'b1;/
port B's read enable not looked at|s/eb <= bre;/eb <= 1'b1;/
no way round for the scores|s/xb <= !bw .*;/xb <= 0;/
a byte enable stuck|s/if \(be\[i\]\)/if (be[i] || i == 1)/
the line buffers' read enable not looked at|s/if \(re\) q <= mem\[ra\];/q <= mem[ra];/
an MLAB row chosen wrongly|s/wa\[AW-1:5\] == r/wa[AW-1:5] == (r ^ 1)/
F
[ $fail = 0 ] && echo "bigfight_ram: PASS" || { echo "bigfight_ram: FAIL"; exit 1; }
