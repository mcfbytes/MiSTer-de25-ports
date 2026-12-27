#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Gameboy_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL
# as GHDL netlists (gb_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit net, or an open input of a core module that upstream does not leave open is a failure
#   slang       Gameboy.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a
#               procedural assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
#   yosys       the netlist of emu: a used bit without a driver, a bit with two, a loop; two planted faults must be seen
# usage: tb/de25/gb_top.sh   (needs GHDL 7, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gb_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/gb_vhdl.sh "$O"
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
e = qfiles.parse('Gameboy_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL gb_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
print('gb_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/gb_stubs.sv $(cat "$O/files") "$O/vhdl.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
core=$(grep -E '^%Warning' "$O/lint.log" | grep -E ': (Gameboy\.sv|rtl/|de25/rtl/)' || true)
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's Verilog:"
echo "$core" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q 'hps_subsys_bfm\|%Warning' "$O/lint.log" || { echo "FAIL gb_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL gb_top verilator:"; echo "$bad" | head -30; fail=1; }
# open inputs (the port's own line follows the message): upstream leaves these open on the DE10 too, and they read 0
bad=$(awk '/^%/ { m = ($1 ~ /PINMISSING/ && $2 ~ /^(Gameboy\.sv|rtl\/|de25\/rtl\/)/) ? $2 " " $NF : ""; next }
	m != "" && /\| *(input|inout)/ { print m; m = "" }' "$O/lint.log" |
	grep -vE "^Gameboy\.sv.* '(joystick_[0-5]_(rumble|ffb)|ps2_(kbd|mouse)_(clk|data)_in|ps2_kbd_led_(status|use)|video_rotated|new_vmode|sd_blk_cnt|ioctl_upload_req|ioctl_upload_index|ioctl_din|joystick)'|^rtl/mappers/mappers\.v.* 'reset'" || true)
[ -z "$bad" ] || { echo "FAIL gb_top, open inputs:"; echo "$bad"; fail=1; }
# slang: a name of the core used above its declaration is a failure: Quartus Prime Pro makes an undriven net of it (16788).
# Not so cheatcodes.sv's two parameters in its port list: constants (the released PSX and SNES ports carry that text)
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") tb/de25/gb_stubs.sv $O/vhdl.v" > "$O/$2" 2>&1 || true
}
sl "" slang_decl.log
bad=$(grep -E '^(Gameboy\.sv|rtl/|de25/rtl/).*: ERROR' "$O/slang_decl.log" | grep -vE "cheatcodes.*'(ADDR_WIDTH|DATA_WIDTH)' used before" || true)
n=$(grep -c "used before its declaration" "$O/slang_decl.log" || true)
[ "$n" -gt 0 ] || { echo "FAIL gb_top: slang did not run"; tail -3 "$O/slang_decl.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL gb_top slang, declarations:"; echo "$bad" | head; fail=1; }
sl --allow-use-before-declare slang.log
grep -q 'ERROR' "$O/slang.log" && { echo "FAIL gb_top slang:"; grep -A2 ERROR "$O/slang.log" | head -20; fail=1; }
echo "slang: $(grep -c 'Warning' "$O/slang.log" || true) warnings"
# emu's netlist. This front end takes no 'Z in the top, no defparam, and no video_freak (one register written by = and <=):
# the first two are changed in a copy, the last is a black box here; verilator reads all of them above.
# Allowed: video.v's shared loop index, and upstream's savestate bits without a driver, which are saved as 0
chk() { # OUT [SED_EDIT_OF_THE_TOP]
	sed -e "s/^\(assign .*=\) *'Z;/\1 '0;/" -e 's/^defparam savestate_ui.*//' \
		-e 's/^savestate_ui savestate_ui/savestate_ui #(.INFO_TIMEOUT_BITS(27)) savestate_ui/' Gameboy.sv > "$O/top_y0.sv"
	sed "${2:-}" "$O/top_y0.sv" > "$O/top_y.sv"
	rm -f "$O/$1.drv" "$O/$1.loop"
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak \
		--keep-hierarchy --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys \
		$(sed "s#^Gameboy\.sv\$#$O/top_y.sv#" "$O/files" | tr '\n' ' ') tb/de25/gb_stubs.sv $O/vhdl.v; proc; tee -o $O/$1.drv check; \
		splitcells; opt_clean; splitnets; tee -o $O/$1.loop check" > "$O/$1.log" 2>&1 || true
	grep -q '^Found and reported [0-9]* problems' "$O/$1.loop" || echo "no verdict: $(grep -m1 ERROR "$O/$1.log")"
	# loops are judged on split cells: a wide cell of cheatcodes.sv's chain looks like one
	{ grep -E '^Warning: (multiple conflicting|Wire .*no driver)' "$O/$1.drv"; grep 'found logic loop' "$O/$1.loop"; } |
		grep -vE 'emu\.gb\.video\.\\i |\\SS_Timer_BACK \[(8|9|29|39|40|41)\] |\\SS_Video1_BACK \[[12]\] ' || true
}
bad=$(chk emu)
echo "yosys: $(grep '^Found' "$O/emu.drv") $(grep '^Found' "$O/emu.loop")"
[ -z "$bad" ] || { echo "FAIL gb_top yosys:"; echo "$bad" | head -20; fail=1; }
chk undriven 's/^assign bk_data = sd_buff_dout;//' | grep -q 'bk_data.*no driver' || { echo "FAIL gb_top: undriven net not seen"; fail=1; }
chk twice 's/^assign bk_data = sd_buff_dout;/&  assign bk_data = 16'"'"'d0;/' | grep -q 'conflicting' || { echo "FAIL gb_top: second driver not seen"; fail=1; }
[ $fail = 1 ] || echo "yosys: no undriven, doubly driven or looping net in emu but the allowed ones; 2 planted faults seen"
[ $fail = 0 ] && echo "gb_top: PASS" || { echo "gb_top: FAIL"; exit 1; }
