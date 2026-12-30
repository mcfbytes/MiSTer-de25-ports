#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two modules whose RAMs have a DE25 form beside their DE10 text (xybots_ram_tb.sv), then planted faults that must fail.
# usage: tb/de25/xybots_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/xybots_ram; mkdir -p "$O"
F="rtl/main/xybots_dpram_be.sv rtl/main/xybots_eeprom_2804.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" $F de25/rtl/xybots_sdp.sv
# ALTERA_RESERVED_QIS: the DE10's RAMs start at 0 as in Quartus, not at the simulation's FF
# shellcheck disable=SC2086
iverilog -E -g2012 -DALTERA_RESERVED_QIS -o "$O/de10.p" $F
sed -E 's/\b(xybots_(dpram_be|eeprom_2804))\b/\1_de10/' "$O/de10.p" > "$O/de10.sv"
run() { iverilog -g2012 -s xybots_ram_tb -o "$O/t.vvp" tb/de25/xybots_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL xybots_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log"; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL xybots_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the new word on a read during a write|s/q <= mem\[ra\];/q <= (we \&\& wa == ra) ? wd : mem[ra];/
the two lanes swapped|s/g \? a_we_hi : a_we_lo/g ? a_we_lo : a_we_hi/
the EEPROM is not erased|s/por_we \? 8'hFF +:/por_we ? 8'h00 :/
a loaded byte lost while the machine is held|s/ee_we = load_we \| \(~init_reset \& \(por_we/ee_we = (~init_reset \& (load_we | por_we/
the bus does not float|s/floating <= busy \|\| oe_n;/floating <= busy;/
F
[ $fail = 0 ] && echo "xybots_ram: PASS" || { echo "xybots_ram: FAIL"; exit 1; }
