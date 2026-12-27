#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as WonderSwan_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL
# as GHDL netlists (ws_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a truncated value, a latch, an incomplete case
#   slang       emu and all below it, read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable; then again without the first rule, for what it hides
#   yosys       the netlists of emu and of the VHDL: every bit that is read has one driver
# then four planted faults, one for each kind of finding.
# ws_top.py judges; what is allowed is in ws_top.allow, each by kind, file and name.
# usage: tb/de25/ws_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ws_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/ws_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('WonderSwan_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL ws_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
print('ws_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
verilate() { # log, file read as WonderSwan.sv
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
		tb/de25/ws_stubs.sv $(sed "s#^WonderSwan\.sv\$#$2#" "$O/files") "$O/swantop.v" "$O/ascal.v" > "$O/$1" 2>&1 || true
}
verilate lint.log WonderSwan.sv
slang() { # log, file read as WonderSwan.sv, options, yosys commands
	yosys -m slang -p "read_slang --std 1800-2017 $3 --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys \
		$(sed "s#^WonderSwan\.sv\$#$2#" "$O/files" | tr '\n' ' ') tb/de25/ws_stubs.sv $O/swantop.v$4" > "$O/$1" 2>&1 || true
}
# the netlist of emu: neither reader names a net with two assigns, or one read but never driven through a port. This
# front end knows no defparam, and no register written by both kinds of assignment (video_freak): one is rewritten, one a black box
NET="--allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak --blackboxed-module SwanTop --keep-hierarchy"
sed 's/^savestate_ui savestate_ui$/savestate_ui #(27) savestate_ui/; /^defparam savestate_ui\.INFO_TIMEOUT_BITS = 27;/d' WonderSwan.sv > "$O/emu.sv"
[ "$(diff WonderSwan.sv "$O/emu.sv" | grep -c '^[<>]')" = 3 ] || { echo "ws_top: FAIL (the defparam is not where it was)"; exit 1; }
slang slang.log WonderSwan.sv --ast-compilation-only ""
slang slang2.log WonderSwan.sv "--ast-compilation-only --allow-use-before-declare" ""
slang check.log "$O/emu.sv" "$NET" "; proc; check"
# and the netlist GHDL made of the VHDL
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
yosys -p "read_verilog -sv $O/a5_tdp.sv; read_verilog $O/swantop.v; hierarchy -check -top SwanTop; proc; check" > "$O/check_vhdl.log" 2>&1 || true
python3 -B -I tb/de25/ws_top.py "$O" || { echo "ws_top: FAIL"; exit 1; }
fail=0
fault() { # name, sed expression, log, what the log must say
	sed "$2" "$O/emu.sv" > "$O/bad.sv"
	if cmp -s "$O/emu.sv" "$O/bad.sv"; then echo "fault $1: the edit found nothing"; fail=1; return; fi
	case $3 in
		bad_v.log)     verilate "$3" "$O/bad.sv";;
		bad_slang.log) slang "$3" "$O/bad.sv" --ast-compilation-only "";;
		*)             slang "$3" "$O/bad.sv" "$NET" "; proc; check";;
	esac
	if grep -qE "$4" "$O/$3"; then echo "fault $1: caught"; else echo "fault $1: MISSED"; fail=1; fi
}
fault "an assign removed"   '/^assign BUTTONS   = 0;/d; s/^assign LED_DISK  = 0;/wire nodrv; assign LED_DISK = {nodrv,1'"'b0"'};/' bad_net.log 'Wire emu\.\\nodrv is used but has no driver'
fault "a net assigned twice" 's/^assign VGA_SCALER= 0;/assign VGA_SCALER= 0; assign VGA_SCALER = CLK_50M;/' bad_net.log 'multiple conflicting drivers for emu\.\\VGA_SCALER'
fault "used before declared" 's/^assign VGA_SCALER= 0;/assign VGA_SCALER= late; wire late = 0;/' bad_slang.log "identifier 'late' used before its declaration"
fault "a narrow bus"         's/^wire link_cable = 1.b0;/wire link_cable = 1'"'b0"'; wire [7:0] thin = HPS_BUS[15:0];/' bad_v.log 'WIDTHTRUNC: .*16 bits'
[ $fail = 0 ] && echo "ws_top: PASS" || { echo "ws_top: FAIL"; exit 1; }
