#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core, without Quartus: every macro of Archie_DE25.qsf, every Verilog file of de25.qip and
# files_de25.qip, the framework's bench stubs for the IP with this core's PLLs, and sys/ascal.vhd as GHDL's netlist.
# Verilator reads it all with -Wall; slang and yosys read emu for early uses, undriven bits, second drivers and loops.
# Every finding in the core fails unless tb/de25/archie_elab.allow names it with a reason; planted faults must be found.
# usage: tb/de25/archie_elab.sh   needs GHDL, verilator 5 and yosys with slang on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "archie_elab.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/archie_elab; rm -rf "$O"; mkdir -p "$O/ghdl"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O/ghdl" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; echo "FAILED: archie_elab, GHDL"; exit 1; }
bad=0
python3 -I tb/de25/archie_decl.py || bad=1
for s in lists judge emu faults; do python3 -I tb/de25/archie_elab.py $s "$O" || bad=1; done
[ $bad = 0 ] && echo "PASSED: archie_elab" || { echo "FAILED: archie_elab"; exit 1; }
