#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Egret with registered ROM and RAM reads (MISTER_DE25) against the DE10-Nano's text, enable by enable (mlc_egret_tb.sv),
# half a second of it. Then three planted faults. Apple's ROM in the repository is needed: do not upload it.
# Needs Verilator 5. usage: sh tb/de25/mlc_egret.sh   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mlc_egret; mkdir -p "$O"; O=$(cd "$O" && pwd)
one() { # name, egret_wrapper.sv, options
	n=$1; w=$2; shift 2
	verilator --binary -j 4 -Wno-fatal -Wno-lint -Wno-style "$@" --Mdir "$O/$n" --top-module tb tb/de25/mlc_egret_tb.sv "$w" \
		rtl/egret/m68hc05_alu.sv rtl/egret/m68hc05_core.sv > "$O/$n.build" 2>&1 || { tail -20 "$O/$n.build"; return 1; }
	"$O/$n/Vtb" +OUT="$O/$n.txt" | tee "$O/$n.log"
}
# the firmware waits for its one-second timer before it lets the 68k go: upstream's own simulation value for it, on both sides
W=$O/egret_wrapper.sv
sed "s/^localparam ONESEC_PERIOD = 22'd4062499;/localparam ONESEC_PERIOD = 22'd8192;/" rtl/egret/egret_wrapper.sv > "$W"
! cmp -s "$W" rtl/egret/egret_wrapper.sv || { echo "mlc_egret: FAIL, the timer was not shortened"; exit 1; }
one de10 $W
one de25 $W +define+MISTER_DE25
[ "$(wc -l < "$O/de10.txt")" -gt 1900000 ] && [ "$(sort -u "$O/de10.txt" | wc -l)" -gt 200 ] ||
	{ echo "mlc_egret: FAIL, the DE10 text did almost nothing"; exit 1; }
grep -q 'released [1-9]' "$O/de10.log" || { echo "mlc_egret: FAIL, the 68k never left reset: no PRAM copy was tested"; exit 1; }
cmp "$O/de10.txt" "$O/de25.txt" || { echo "mlc_egret: FAIL"; exit 1; }
fault() { # name, sed expression
	sed "$2" $W > "$O/$1.sv"
	! cmp -s "$O/$1.sv" $W || { echo "mlc_egret: FAIL, the fault $1 was not planted"; exit 1; }
	one $1 "$O/$1.sv" +define+MISTER_DE25
	[ "$(wc -l < "$O/$1.txt")" = "$(wc -l < "$O/de10.txt")" ] || { echo "mlc_egret: FAIL, $1 did not finish"; exit 1; }
	n=$(cmp "$O/de10.txt" "$O/$1.txt" | sed 's/.*line //') || true
	[ -n "$n" ] || { echo "mlc_egret: FAIL, the fault $1 was not seen"; exit 1; }
	echo "fault $1: caught at enable $n"
}
fault late_rom "s/^always @(posedge clk) rom_q <= rom\[rom_addr\];/always @(posedge clk) if (cen) rom_q <= rom[rom_addr];/"
fault late_ram "s/^    ram_q   <= intram\[ram_addr\];/    if (cen) ram_q <= intram[ram_addr];/"
fault pram_copy "s/pram_copy_idx + 9'h070;/pram_copy_idx + 9'h071;/"
rm -f "$O"/*.txt
echo "mlc_egret: PASS"
