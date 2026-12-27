#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# CD and CDDA sectors at the OCRAM player's pace (neogeo_cdsec_tb.sv); with the DE10's 16-clock strobe it must fail.
# usage: tb/de25/neogeo_cdsec.sh   needs verilator on PATH   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_cdsec; mkdir -p "$O"
CD=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE \(rtl\/cd\/.*\)$/\2/p' de25/files_de25.qip)
# shellcheck disable=SC2086
verilator --binary --timing -j 1 -O3 -DMISTER_DE25 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-MULTITOP \
	--top-module tb --Mdir "$O/obj" tb/de25/neogeo_cdsec_tb.sv $CD de25/rtl/dpram_a5.sv > "$O/build.log" 2>&1 ||
	{ echo "FAILED: neogeo_cdsec, build"; grep '%Error' "$O/build.log" | head; exit 1; }
f=0
"$O/obj/Vtb" | grep -v '^- ' > "$O/port.log" || :; cat "$O/port.log"; grep -q '^PASS' "$O/port.log" || f=1
"$O/obj/Vtb" +stretch=1 | grep -v '^- ' > "$O/stretch.log" || :
if grep -q '^PASS' "$O/stretch.log"; then echo "FAIL fault de10_strobe: not caught"; f=1; else echo "ok   fault de10_strobe: caught"; fi
if [ $f = 0 ]; then echo "PASSED: neogeo_cdsec"; else echo "FAILED: neogeo_cdsec"; exit 1; fi
