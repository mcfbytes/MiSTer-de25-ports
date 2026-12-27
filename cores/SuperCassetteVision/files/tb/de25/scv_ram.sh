#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/scv_ram_a5.sv against the DE10 text of the RAMs it replaces (tb/de25/scv_ram_tb.sv), then plants two
# faults that the bench must find: a video RAM that ignores its select, and a CPU RAM without the forwarded byte.
# usage: tb/de25/scv_ram.sh [CLOCKS]   env: DE25_TB_OUT (default tb/out/de25)   needs iverilog
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/scv_ram; mkdir -p "$O"
run() {   # NAME [DEFINE]: builds and runs the bench, its log in $O/NAME.log
	iverilog -g2012 -DSCV_A5_RDW_BAD ${2:+-D$2} -s scv_ram_tb -o "$O/$1.vvp" tb/de25/scv_ram_tb.sv de25/rtl/scv_ram_a5.sv
	vvp -n "$O/$1.vvp" "+n=${CLOCKS}" > "$O/$1.log"
}
CLOCKS=${1:-200000}
run clean; cat "$O/clean.log"
grep -q '^PASS scv_ram' "$O/clean.log" || { echo "scv_ram: FAIL"; exit 1; }
for f in VRAM WRAM; do
	run "fault_$f" "SCV_RAM_FAULT_$f"
	grep -q '^FAIL scv_ram' "$O/fault_$f.log" && echo "ok   planted fault $f found" || { echo "scv_ram: FAIL, planted fault $f not found"; exit 1; }
done
echo "scv_ram: PASS"
