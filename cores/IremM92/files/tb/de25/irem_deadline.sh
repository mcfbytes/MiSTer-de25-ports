#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The sprite fetch's deadline, DE25 controller beside the DE10's (irem_deadline_tb.sv). Timing only.
# usage: tb/de25/irem_deadline.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irem_deadline; mkdir -p "$O"
# the two controller texts irem_sdram.sh prepares for Icarus
S=${DE25_TB_OUT:-tb/out/de25}/irem_sdram
[ -s "$S/de25.sv" ] && [ -s "$S/de10.sv" ] && [ "$S/de25.sv" -nt rtl/sdram.sv ] || { echo "FAIL irem_deadline: run tb/de25/irem_sdram.sh first"; exit 1; }
iverilog -g2012 -s irem_deadline_tb -o "$O/dl.vvp" "$S/de25.sv" "$S/de10.sv" sys/de25/de25_sdram_clk.sv tb/de25/irem_deadline_tb.sv > "$O/dl.err" 2>&1 \
	|| { grep error "$O/dl.err"; echo "FAIL irem_deadline: does not compile"; exit 1; }
vvp -n "$O/dl.vvp" > "$O/dl.log" 2>&1 || true
grep -E '^DE|^PASS|^FAIL' "$O/dl.log"
grep -q '^PASS' "$O/dl.log" && echo "irem_deadline: PASS" || { echo "irem_deadline: FAIL"; exit 1; }
