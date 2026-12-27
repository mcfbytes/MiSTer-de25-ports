#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core, without Quartus (de25/NOTES.md, "The scripts").
# usage: tb/de25/cv_elab.sh   needs GHDL 4, verilator 5 and yosys with slang on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "cv_elab.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/cv_elab; rm -rf "$O"; mkdir -p "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I tb/de25/cv_elab.py lists "$O"
G="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$O"
# shellcheck disable=SC2046,SC2086
ghdl -a $G $(cat "$O/vhdl")
for e in t65 vdp18_core; do
	# shellcheck disable=SC2086
	ghdl --synth $G --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { cat "$O/$e.err"; echo "FAILED: cv_elab, GHDL on $e"; exit 1; }
	[ ! -s "$O/$e.err" ] || { echo "GHDL on $e (to be read):"; cat "$O/$e.err"; }
done
mkdir -p "$O/ascal"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O/ascal" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; echo "FAILED: cv_elab, GHDL on ascal"; exit 1; }
python3 -I tb/de25/cv_elab.py wrap "$O"
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I"$O" -I. -Isys/de25 -Isys \
	--top-module de25_top -f "$O/verilog.f" > "$O/lint.log" 2>&1 || rc=$?
echo "cv_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
bad=0
for s in judge emu faults; do python3 -I tb/de25/cv_elab.py $s "$O" || bad=1; done
[ $bad = 0 ] && echo "PASSED: cv_elab" || { echo "FAILED: cv_elab"; exit 1; }
