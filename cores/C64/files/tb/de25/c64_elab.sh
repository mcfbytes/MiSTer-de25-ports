#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core, without Quartus (de25/NOTES.md, "Checks"): Verilator reads the whole design; then slang
# (use before declaration) and yosys (each used bit of `emu` has one driver), which Verilator does not report.
# usage: tb/de25/c64_elab.sh [faults]   needs GHDL, verilator 5 and yosys with slang on PATH; env DE25_TB_OUT (default tb/out/de25)
#   faults: planted faults in c64.sv, in a scratch copy of the tree; each must fail with its own message
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = faults ]; then
	mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; L=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c64_elab_f.XXXXXX"); L=$(cd "$L" && pwd); trap 'rm -rf "$L"' EXIT
	mkdir "$L/t"; tar -cf - --exclude=./releases --exclude=./.git --exclude=./tb/out . | tar -xf - -C "$L/t"; bad=0; n=0
	while IFS='|' read -r name want expr; do
		n=$((n + 1)); sed "$expr" c64.sv > "$L/t/c64.sv"
		if cmp -s c64.sv "$L/t/c64.sv"; then echo "FAIL fault $name: the edit matched nothing"; bad=1; continue; fi
		if DE25_TB_OUT=$L/o sh "$L/t/tb/de25/c64_elab.sh" > "$L/log" 2>&1; then echo "FAIL fault $name: not caught"; bad=1
		elif grep -q "^FAIL.*$want" "$L/log"; then echo "ok   fault $name: $(grep -m1 "^FAIL.*$want" "$L/log" | cut -c1-150)"
		else echo "FAIL fault $name: failed without '$want'"; tail -3 "$L/log"; bad=1; fi
	done <<'F'
no_declaration|IMPLICIT.*mem_open|s/sdram_parked, mem_open;/sdram_parked;/
late_declaration|slang.*'clk64_ph' used before|s/^wire clk64_ph;//;s/^reg        ntscd = 0, ntscd2 = 0;/&\nwire clk64_ph;/
no_driver|yosys.*DDRAM_CLK.*no driver|s/^assign DDRAM_CLK .*//
two_drivers|yosys.*conflicting.*DDRAM_CLK|s/^assign DDRAM_CLK .*/&\nassign DDRAM_CLK = clk64;/
narrow_net|WIDTHTRUNC.*ASSIGNDLY|s/^reg  \[8:0\] ddr_owed = 9'd0;/reg  [7:0] ddr_owed = 8'd0;/
open_input|PINMISSING.*ntsc|/^	\.ntsc(ntsc_r),/d
F
	[ $bad = 0 ] && echo "PASSED: c64_elab faults, $n planted faults caught" || { echo "FAILED: c64_elab faults"; exit 1; }
	exit 0
fi
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "c64_elab.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/c64_elab; rm -rf "$O"; mkdir -p "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I tb/de25/c64_elab.py lists "$O"
G="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$O"
# shellcheck disable=SC2046,SC2086
ghdl -a $G $(cat "$O/vhdl")
for e in fpga64_sid_iec video_sync iecdrv_via6522 t65; do
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { cat "$O/$e.err"; echo "FAILED: c64_elab, GHDL on $e"; exit 1; }
	[ ! -s "$O/$e.err" ] || { echo "GHDL on $e (to be read):"; cat "$O/$e.err"; }
done
mkdir -p "$O/ascal"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O/ascal" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; echo "FAILED: c64_elab, GHDL on ascal"; exit 1; }
python3 -I tb/de25/c64_elab.py wrap "$O"
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I"$O" -I. -Isys/de25 -Isys \
	--top-module de25_top -f "$O/verilog.f" > "$O/lint.log" 2>&1 || rc=$?
echo "c64_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
fail=0
python3 -I tb/de25/c64_elab.py judge "$O" || fail=1
# emu alone, with the netlists; the framework's video_freak is a black box, as this front end takes no register written by both
# kinds of assignment, and so are the PLLs' models. VERILATOR picks the stand-ins' text without delays
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu -DVERILATOR -I$O -I. -Isys/de25 -Isys $(sed 's/^+define+/-D/; /de25\/de25_top\.sv$/d;' "$O/verilog.f" | tr '\n' ' ')"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || :
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak --blackboxed-module c64_pll_model $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || :
python3 -I tb/de25/c64_elab.py drivers "$O" || fail=1
[ $fail = 0 ] && echo "PASSED: c64_elab" || { echo "FAILED: c64_elab"; exit 1; }
