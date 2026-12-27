#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core, without Quartus (de25/NOTES.md, "Checks"). Needs framework fix C21 (sd_card.sv).
# usage: tb/de25/atom_elab.sh [F]   F: planted faults, each of which must be named. Needs GHDL 4 or later, Verilator 5
# and yosys with slang on PATH; env DE25_TB_OUT (default tb/out/de25), FILE and FAULT: a sed script for a copy of FILE
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "atom_elab.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/atom_elab
if [ "${1:-}" = F ]; then
	L=$O.faults; rm -rf "$L"; mkdir -p "$L"
	DE25_TB_OUT=$L/base sh -c 'mkdir -p "$DE25_TB_OUT"; exec sh tb/de25/atom_elab.sh' > "$L/base.log" 2>&1 || { tail -20 "$L/base.log"; echo "FAILED: atom_elab faults, the design without a fault"; exit 1; }
	# name ~ file ~ what the log must name ~ sed script
	while IFS='~' read -r n f w s; do
		( mkdir -p "$L/$n"
		if FILE=$f FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/atom_elab.sh > "$L/$n.log" 2>&1; then echo "MISSED $n"
		elif grep -qE "^FAIL .*$w" "$L/$n.log"; then echo "ok   $n"
		else echo "MISSED $n: failed, but without $w"; tail -3 "$L/$n.log"; fi > "$L/$n.res" ) &
	done <<'LIST'
no_declaration~AcornAtom.sv~IMPLICIT .*vsdmiso~s/sdss, vsdmiso;/sdss;/
late_use~AcornAtom.sv~slang .*'clk_32' used before its declaration~s/^wire        clk_sys, clk_32, reset;/wire clk_sys, reset;/; s/^wire clk_42;/wire clk_42, clk_32;/
no_driver~AcornAtom.sv~yosys .*sid_audio is used but has no driver~s/\.sid_audio_d(sid_audio),/.sid_audio_d(),/
two_assigns~AcornAtom.sv~conflicting drivers.*sdmiso~s/^assign SD_CS .*/&\nassign sdmiso = tape_out;/
two_clocks~AcornAtom.sv~MULTIDRIVEN .*sd_act~s/^always @(posedge clk_42) scale .*/&\nalways @(posedge clk_42) sd_act <= 0;/
narrow_net~AcornAtom.sv~WIDTH[A-Z]* .*mem_addr~s/^wire \[17:0\] mem_addr;/wire [16:0] mem_addr;/
open_input~AcornAtom.sv~PINMISSING .*clk_avr~/\.clk_avr(clk_main)/d
wrong_pin~AcornAtom.sv~PINNOTFOUND .*osd_brake~s/\.osd_break(osd_break),$/.osd_brake(osd_break),/
latch~rtl/audio_mix.sv~LATCH .*~s/^endmodule/reg lt; always @(*) if (speaker_en) lt = beeper;\nendmodule/
vhdl_no_driver~de25/rtl/mc6847_a5.vhd~GHDL .*cvbs_char_d_o~/^    cvbs_char_d_o <= /d
vhdl_irq_open~de25/rtl/AVR8_a5.vhd~GHDL .*core_irqlines~s/core_irqlines(15 downto 8) <=/core_irqlines(13 downto 8) <=/
vhdl_two~de25/rtl/AtomFpga_Core_a5.vhd~vhdl.*sid_we~s/^    kbd_reset     <= .*/&\n    sid_we <= ext_reset_n;/
LIST
	wait
	cat "$L"/*.res
	n=$(cat "$L"/*.res | grep -c '^ok ' || :)
	[ "$n" = 12 ] || { echo "FAILED: atom_elab faults, $n of 12 named"; exit 1; }
	echo "PASSED: atom_elab faults, 12 of 12 named"; exit 0
fi
rm -rf "$O"; mkdir -p "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -B -I tb/de25/atom_elab.py lists "$O"
if [ -n "${FAULT:-}" ]; then
	mkdir -p "$O/f/$(dirname "$FILE")"; sed "$FAULT" "$FILE" > "$O/f/$FILE"
	! cmp -s "$FILE" "$O/f/$FILE" || { echo "atom_elab.sh: the fault changes nothing"; exit 3; }
	sed -i "s#^$FILE\$#$O/f/$FILE#" "$O/vhdl" "$O/verilog.f"
	grep -q "^$O/f/$FILE" "$O/vhdl" "$O/verilog.f"
fi
# -fexplicit: numeric "=" of the package a file uses, as Quartus takes it (T65_MCode.vhd, as upstream's own ghdl_synth.sh)
G="--std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=$O"
# shellcheck disable=SC2046,SC2086
ghdl -a $G $(cat "$O/vhdl") 2> "$O/analysis.err" || { cat "$O/analysis.err"; echo "FAILED: atom_elab, GHDL"; exit 1; }
e=atomfpga_core
# without --latches: a latch in the VHDL is an error here
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" || { sed 's/^/FAIL vhdl /' "$O/$e.err" | cut -c1-240; echo "FAILED: atom_elab, GHDL on $e"; exit 1; }
# the entities with open outputs once more as tops (not the AVR, whose generics have no defaults): GHDL says nothing about a signal that only an open output reads
for u in mc6847 T65 M6522 I82C55 Pointer AtomPL8; do
	# shellcheck disable=SC2086
	ghdl --synth $G --out=none $u > /dev/null 2> "$O/unit_$u.err" || { cat "$O/unit_$u.err"; echo "FAILED: atom_elab, GHDL on $u"; exit 1; }
done
# GHDL's Verilog writer drops `sig <= port` aliases: upstream's own tool puts them back, from the VHDL netlist
# shellcheck disable=SC2086
ghdl --synth $G --out=vhdl $e > "$O/$e.netlist.vhd" 2> "$O/$e.vhd.err"
python3 -B -I verilator/tools/fix_port_aliases.py "$O/$e.v" "$O/$e.netlist.vhd"
mkdir -p "$O/ascal"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O/ascal" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err" || { cat "$O/ascal.err"; echo "FAILED: atom_elab, GHDL on ascal"; exit 1; }
python3 -B -I tb/de25/atom_elab.py wrap "$O"
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -I"$O" -I. -Isys/de25 -Isys -Irtl \
	--top-module de25_top -f "$O/verilog.f" > "$O/lint.log" 2>&1 || rc=$?
echo "atom_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
# Verilator names neither a net used above its declaration nor two assigns on one net: slang and yosys on emu
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu -I$O -I. -Isys/de25 -Isys -Irtl $(sed -n 's/^+define+/-D/p' "$O/verilog.f" | tr '\n' ' ')"
SL="$SL $(grep -v '^+\|de25/de25_top\.sv\|hps_subsys_bfm' "$O/verilog.f" | tr '\n' ' ')"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
# yosys' `proc` needs over 10 minutes for the machine's netlist: a black box there, GHDL's messages name its open signals and
# refuse its double drivers. The Verilog modules inside it are read as tops of their own
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module atomfpga_core_nl --blackboxed-module altera_syncram --blackboxed-module de25_pll_core --blackboxed-module de25_pll_vid $SL; hierarchy -top emu; proc; check" > "$O/yosys.log" 2>&1 || true
# yosys-slang takes no `<=` in an initial block: a copy of the SID's two tables with `=` there (the bench reads no data)
mkdir -p "$O/sid"; cp rtl/SID/*.v "$O/sid/"; sed -i -E 's/^(\s*(coeff|divmul)\[[0-9]+\] *)<=/\1=/' "$O/sid/sid_coeffs.v" "$O/sid/sid_filters.v"
for m in keyboard godil_vga80 sid6581; do
	yosys -m slang -p "read_slang --allow-use-before-declare --top $m rtl/keyboard.sv rtl/godil_vga80.sv $(echo "$O"/sid/*.v); hierarchy -top $m; proc; flatten; check" > "$O/yosys_$m.log" 2>&1 || true
done
python3 -B -I tb/de25/atom_elab.py judge "$O"
