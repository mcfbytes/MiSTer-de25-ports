#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/fdc as the DE25-Nano builds it, with archimedes_top.v's parameters, a slow host and a CPU that moves on early
# (tb/de25/archie_fdc_tb.sv): five sectors written and read back, block number and drive held from request to ack.
# Planted faults: without the held address, and with the live drive number for the second half, it must fail.
# usage: tb/de25/archie_fdc.sh   (needs Verilator 5: every register starts at 0, as on the device)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "archie_fdc.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/archie_fdc
rm -rf "$O"; mkdir -p "$O"
fail=0
while IFS='|' read -r name want expr; do
	mkdir "$O/$name"; sed "$expr" rtl/fdc/fdc1772.sv > "$O/$name/fdc1772.sv"
	if [ -n "$expr" ] && cmp -s rtl/fdc/fdc1772.sv "$O/$name/fdc1772.sv"; then echo "FAIL archie_fdc $name: the edit matched nothing"; fail=1; continue; fi
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --top-module tb \
		--Mdir "$O/$name/obj" -DMISTER_DE25 tb/de25/archie_fdc_tb.sv "$O/$name/fdc1772.sv" rtl/fdc/floppy.v \
		de25/rtl/fdc1772_dpram_a5.sv de25/rtl/ram_a5.sv > "$O/$name/log" 2>&1 || { tail -20 "$O/$name/log"; exit 1; }
	"$O/$name/obj/Vtb" > "$O/$name/log" 2>&1 || true
	if grep -q '^PASS' "$O/$name/log"; then r=PASS; elif grep -q '^FAIL' "$O/$name/log"; then r=FAIL; else r=none; fi
	echo "archie_fdc $name: $(grep -m1 'BENCH\|^PASS\|^FAIL' "$O/$name/log")"
	[ $r = "$want" ] || { echo "FAIL archie_fdc $name: $r, wanted $want"; fail=1; }
done <<'R'
core|PASS|
live_address|FAIL|s/assign sd_lba = sd_lba_req;/assign sd_lba = sd_lba_sec;/
live_drive|FAIL|s/sd_wr\[sd_req_fdn\] <= 1;/sd_wr[fdn] <= 1;/
R
[ $fail = 0 ] && echo "PASSED: archie_fdc" || { echo "FAILED: archie_fdc"; exit 1; }
