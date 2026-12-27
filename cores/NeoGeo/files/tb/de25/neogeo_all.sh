#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Every check of this port, one after another (de25/NOTES.md, "Checks"). Needs python3, iverilog, verilator, ghdl and
# yosys with slang on PATH; about two hours on one thread. usage: tb/de25/neogeo_all.sh   env: DE25_TB_OUT
cd "$(dirname "$0")/../.." || exit 2
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"; f=0
r() { n=$1; shift; if "$@" > "$O/$n.log" 2>&1; then echo "ok   $n"; else echo "FAIL $n ($O/$n.log)"; f=1; fi; }
r port-check python3 -I de25/tools/port-check.py --pre NeoGeo_DE25
r lint-a5 sh de25/tools/lint-a5.sh --strict
r fwdref python3 -I de25/tools/fwdref_scan.py
r static sh tb/de25/static.sh
for t in de10_same vhdl top ram sdram ddram clksw cdsec sys; do r neogeo_$t sh tb/de25/neogeo_$t.sh; done
exit $f
