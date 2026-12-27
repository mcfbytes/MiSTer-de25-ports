#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as 3DO_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), sys/ascal.vhd as a
# GHDL netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit or doubly driven net; in the core's files also an undriven net,
#               an open input, a latch, a loop, a net narrower than the port that drives it and a cut value
#   slang       emu as IEEE 1800: use before declaration, a procedural assignment to a net
#   yosys       emu's netlist: a used bit without a driver or with two, a loop. Verilator sees neither two assigns to one
#               net nor late declarations
# p3do_top_check.py judges the logs, p3do_top.allow holds what may pass. Then planted faults must be reported.
# usage: tb/de25/p3do_top.sh   needs GHDL, Verilator 5, yosys with slang; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/p3do_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins, its one-output core PLL replaced by the four outputs of de25/core_mhz
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/stubs.sv"
cat >> "$O/stubs.sv" <<'SVEOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3, locked} = {{4{refclk & ~rst}}, ~rst};
endmodule
SVEOF
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('3DO_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
vhd = [x.value for x in e if x.kind == 'VHDL_FILE']
if missing or vhd != ['sys/ascal.vhd']: sys.exit('FAIL p3do_top: missing %s, VHDL %s' % (missing, vhd))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + x.value for x in e if x.kind == 'VERILOG_MACRO') + '\n')
print('p3do_top: %d Verilog files' % len(hdl))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
rc=0
CHK="python3 -B -I tb/de25/p3do_top_check.py"
ver() {   # LOG FILE_LIST
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/lp4b_emif_stub.sv "$O/stubs.sv" \
		$(cat "$2") "$O/ascal.v" > "$1" 2>&1 || true
}
# yosys's front end stops at a static function's own variable; the core's functions set theirs before they read them
mkdir -p "$O/auto"; sed 's/^\tfunction bit/\tfunction automatic bit/' rtl/3DO/3DO_pkg.sv > "$O/auto/3DO_pkg.sv"
sed 's/^\tfunction \(bit\|DecInstr_t\)/\tfunction automatic \1/' rtl/ARM6/ARM6_pkg.sv > "$O/auto/ARM6_pkg.sv"
auto() { sed "s#^rtl/.*/\(3DO_pkg\|ARM6_pkg\)\.sv\$#$O/auto/\1.sv#" "$1" > "$1.y"; }
sl() {    # LOG FILE_LIST OPTIONS PASSES
	yosys -m slang -p "read_slang --std 1800-2017 --error-limit 0 $3 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$2") $O/stubs.sv$4" > "$1" 2>&1 || true
}
# black boxes: the RAM leaves (loops that clear up to 128 Kbit; verilator and p3do_ram.sh cover them) and the framework's
# video_freak, whose mix of = and <= this front end refuses
BOX="--allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --blackboxed-module video_freak
	--blackboxed-module p3do_tdp --blackboxed-module p3do_sdp --blackboxed-module p3do_dpram"
BOX=$(echo "$BOX" | tr '\n\t' '  ')
ver "$O/lint.log" "$O/files";                                  $CHK verilator "$O/lint.log" || rc=1
sl "$O/slang.log" "$O/files" --ast-compilation-only "";        $CHK slang "$O/slang.log" || rc=1
auto "$O/files"; sl "$O/yosys.log" "$O/files.y" "$BOX" "; hierarchy; proc; check; flatten; check"; $CHK yosys "$O/yosys.log" || rc=1
plant() { # NAME CHECK FILE WHAT_MUST_BE_REPORTED SED
	mkdir -p "$O/f/$(dirname "$3")"; sed "$5" "$3" > "$O/f/$3"
	cmp -s "$3" "$O/f/$3" && { echo "FAIL fault $1 changes nothing"; rc=1; return; }
	# the file keeps its path in the messages, so that the allowances still match
	sed "s#^$3\$#$O/f/$3#" "$O/files" > "$O/f/files"
	case $2 in
		verilator) ver "$O/f/log" "$O/f/files" ;;
		slang) sl "$O/f/log" "$O/f/files" --ast-compilation-only "" ;;
		yosys) auto "$O/f/files"; sl "$O/f/log" "$O/f/files.y" "$BOX" "; hierarchy; proc; check; flatten; check" ;;
	esac
	sed -i "s#$O/f/##g; s#${O#"$PWD"/}/f/##g" "$O/f/log"
	if $CHK "$2" "$O/f/log" | grep "^FAIL" | grep -q "$4"; then echo "ok   fault $1: $2 reports it"
	else echo "FAIL fault $1: $2 does not report '$4'"; $CHK "$2" "$O/f/log" | head -4; rc=1; fi
}
plant wait_undriven verilator 3DO.sv "UNDRIVEN.*ioctl_wait" '/assign ioctl_wait = /d'
plant wait_no_driver yosys 3DO.sv "ioctl_wait.*no driver" '/assign ioctl_wait = /d'
plant narrow_net verilator 3DO.sv "WIDTHEXPAND.*'io_dout'" 's/^\twire \[31: 0\] ddr_io_do;/\twire [30: 0] ddr_io_do;/'
plant open_input verilator 3DO.sv "PINMISSING.*'clk_sdr'" '/^\t\t\.clk_sdr(clk_sdr),/d'
plant two_drivers yosys 3DO.sv "conflicting drivers.*ioctl_wait" 's/^\tassign ioctl_wait = .*/&\n\tassign ioctl_wait = ddr_io_busy;/'
plant latch yosys rtl/ARM6/ARM6_CORE.sv "loop through rtl/ARM6/ARM6_CORE.sv" 's/^`ifdef MISTER_DE25$/`ifdef P3DO_NEVER_SET/'
plant late slang 3DO.sv "'ddr_io_busy' used before" 's/^\twire         ddr_io_busy;//; s/^\twire         ddr_nvram_busy;/&\n\twire ddr_io_busy;/'
[ $rc = 0 ] && echo "p3do_top: PASS" || { echo "p3do_top: FAIL"; exit 1; }
