#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core, without Quartus: names, ports, widths, drivers. After the AcornElectron port's elk_elab.sh.
# Needs the framework's sys/sd_card.sv without altsyncram (de25/NOTES.md, "Needs framework").
# Verilator reads all of it; slang then finds names used above their declaration and yosys undriven nets, two drivers and loops
# (module by module, then flattened), which Verilator does not report, on emu with the VHDL's netlists.
# usage: tb/de25/zxn_elab.sh [F]   F: planted faults, each of which must be named; env DE25_TB_OUT (default tb/out/de25)
# needs GHDL 4, verilator 5 and yosys with its slang plugin on PATH
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/zxn_elab_f; mkdir -p "$L"; bad=0; n=0
	while IFS='|' read -r name want f; do
		n=$((n + 1))
		if FAULT=$f DE25_TB_OUT=$L/$name sh tb/de25/zxn_elab.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif w=$(grep -m1 "^FAIL $want" "$L/$name.log"); then echo "ok   fault $name: $(printf '%s' "$w" | cut -c1-150)"
		else echo "FAIL fault $name: failed, but without $want"; tail -3 "$L/$name.log"; bad=1; fi
	done <<'EOF'
no_declaration|IMPLICIT.*vsdmiso1|ZXNext.sv /^wire vsdmiso1;/d
late_use|SLANG.*sdmosi.* used before|ZXNext.sv /^wire sdmosi;/d;s/^assign SD_CS .*/&\nwire sdmosi;/
no_driver|YOSYS.*sdram_ready.* no driver|ZXNext.sv s/\.ready(sdram_ready)/.ready()/
two_drivers|YOSYS.*conflicting|ZXNext.sv s/^assign CLK_VIDEO = CLK_56;/&\nassign sdss1 = clk_sys;/
wrong_pin|PINNOTFOUND.*clk_57|ZXNext.sv s/\.clk_56(CLK_56)/.clk_57(CLK_56)/
open_input|PINMISSING.*ear_port_i|ZXNext.sv /^\t\.ear_port_i /d
narrow_wire|WIDTH.*RAM_B_DO|ZXNext.sv s/^wire  \[7:0\] RAM_B_DO;/wire  [3:0] RAM_B_DO;/
cut_value|WIDTHTRUNC.*rtl.mister.rtc.sv|rtl/mister/rtc.sv s/<= RTC\[6:0\];/<= RTC[16:0];/
latch|LATCH.*sdram_a5|de25/rtl/sdram_a5.sv s/^wire  \[7:0\] data_byte = .*/reg [7:0] data_byte; always @* if(f_byte) data_byte = data_reg[15:8];/
vhdl_no_driver|GHDL.*ce_14f.* never assigned|de25/rtl/zxnext_top_a5.vhd s/^   ce_14f <= .*//
EOF
	[ $bad = 0 ] && echo "PASSED: zxn_elab F, $n planted faults named" || { echo "FAILED: zxn_elab F"; exit 1; }
	exit 0
fi
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "zxn_elab.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/zxn_elab; rm -rf "$O"; mkdir -p "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I tb/de25/zxn_elab.py lists "$O"
G="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=$O"      # an expression in a port map: VHDL-93 has none
# shellcheck disable=SC2046,SC2086
ghdl -a $G $(cat "$O/vhdl") 2> "$O/ghdl_a.err" || { cat "$O/ghdl_a.err"; echo "FAILED: zxn_elab, GHDL"; exit 1; }
for e in zxnext_top tzxplayer; do
	# shellcheck disable=SC2086
	ghdl --synth $G --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { grep error "$O/$e.err"; echo "FAILED: zxn_elab, GHDL on $e"; exit 1; }
done
mkdir -p "$O/ascal"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O/ascal" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; echo "FAILED: zxn_elab, GHDL on ascal"; exit 1; }
python3 -I tb/de25/zxn_elab.py wrap "$O"
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -I"$O" -I. -Isys/de25 -Isys \
	--top-module de25_top -f "$O/verilog.f" > "$O/lint.log" 2>&1 || rc=$?
echo "zxn_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
# video_freak: yosys refuses its mix of blocking and non-blocking assignments; the released cores build that framework file
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(sed -n 's/^+define+/-D/p' "$O/verilog.f" | tr '\n' ' ') -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v '^+\|de25_top\.sv\|hps_subsys_bfm\|/netlists\.v\|/wrap\.sv' "$O/verilog.f" | tr '\n' ' ') tb/de25/zxn_syncram.sv $O/core_nl.v $O/core_wrap.sv"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || :
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SL; hierarchy; proc; check; flatten; check" > "$O/yosys.log" 2>&1 || :
python3 -I tb/de25/zxn_elab.py judge "$O"
