#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as NGPC_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error or implicit net is a failure; in the core's files also a port width mismatch
#               or truncation, an undriven net, a latch and a missing pin, less the hps_io pins NGPC.sv leaves open (OPEN)
#   slang       NGPC.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro. The framework's sys/ files have such uses
#               of their own (hps_io.sv's VD and others); they are not this core's and are not counted
#   yosys       emu elaborated whole; its check command: two drivers, an undriven net that is read, a combinational loop
#   controls    the DE10 text of ngp_snd.sv must fail slang, and the faults planted in ngp_mixer.sv must fail verilator and yosys
# usage: tb/de25/ngpc_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ngpc_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('NGPC_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL ngpc_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
open(O + '/inc', 'w').write(''.join('-I%s\n' % os.path.normpath('de25/' + d) for d in inc))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('ngpc_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
fail=0
# NAME FILELIST: emu read in full by the same front end, then yosys's own driver check into NAME.log. video_freak, the
# framework's, mixes the two kinds of assignment in one block, which this front end does not take: a black box here
drive() {
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --blackboxed-module video_freak \
		--error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/ngpc_stubs.sv; proc; check; opt_clean" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: verilator over the whole design into NAME.log
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys $(cat "$O/inc") --top-module de25_top tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/ngpc_stubs.sv $(cat "$2") "$O/ascal.v" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: slang over emu into NAME.log
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/ngpc_stubs.sv" > "$O/$1.log" 2>&1 || true
}
CORE='(NGPC\.sv|rtl/|de25/rtl/|ctl/)'
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-(WIDTH[A-Z]*|UNDRIVEN|LATCH|PINMISSING): $CORE"
vlint lint "$O/files"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
# hps_io's pins for features the core has not got: more pads, analog, rumble, force feedback, PS/2 ports, uploads
OPEN='joystick_([1-5]|[lr]t?_analog_[0-5]|[0-5]_rumble|[0-5]_ffb)|(paddle|spinner)_[0-5]|ps2_(kbd|mouse)_\w+|ps2_mouse'
OPEN="$OPEN|direct_video|video_rotated|new_vmode|ioctl_(upload|upload_req|upload_index|din|rd|file_ext)|sdram_sz|TIMESTAMP"
own=$(grep -E "$WARN" "$O/lint.log" | grep -vE "^%Warning-PINMISSING: NGPC\.sv:.*'($OPEN)'" || true)
grep -q '%Warning' "$O/lint.log" || { echo "FAIL ngpc_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL ngpc_top verilator:"; echo "$bad" | head -30; fail=1; }
[ -z "$own" ] || { echo "FAIL ngpc_top, the core's files:"; echo "$own" | head -30; fail=1; }
slang slang "$O/files"
grep -q 'slang\|SLANG' "$O/slang.log" || { echo "FAIL ngpc_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL ngpc_top slang:"; echo "$bad" | head -30; fail=1; }
drive drive "$O/files"
# allowed, one net each: ext_bus, emu drives [32] and [15:0], hps_io's inout EXT_BUS the rest (this front end takes the
# whole inout for a driver); ngp_intc.sv's and t6w28.sv's `integer i`, the loop counter of several always blocks and read
# in no other place (PSX's fitted psx_ram_a5.sv has the same); Hq2x's mono, left open by sys/scandoubler.v, filter off here
EXT='conflict for .ext_bus \[(32|1[0-5]|[0-9])\] between cell hps_io\.EXT_BUS and constant'
EXT="$EXT|conflicting drivers for emu\\..mainboard\.soc\.(mcu\.u_intc|snd\.u_psg)\.i \["
EXT="$EXT|^Warning: Wire video_mixer.emu\.video_mixer\..sd\.Hq2x\.mono is used but has no driver"
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/drive.log" | \
	grep -vE "$EXT" || true)
[ -z "$bad" ] || { echo "FAIL ngpc_top drivers:"; echo "$bad" | head -30; fail=1; }
# the controls, on copies under $O/ctl
mkdir -p "$O/ctl"
sed 's/MISTER_DE25$/NGPC_CTL_OFF/' rtl/snd/ngp_snd.sv > "$O/ctl/ngp_snd.sv"
sed 's/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/' rtl/snd/ngp_mixer.sv > "$O/ctl/ngp_mixer.sv"
sed "s|^rtl/snd/ngp_snd.sv\$|$O/ctl/ngp_snd.sv|" "$O/files" > "$O/files_s"
sed "s|^rtl/snd/ngp_mixer.sv\$|$O/ctl/ngp_mixer.sv|" "$O/files" > "$O/files_v"
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; drive ctl_drive "$O/files_v"
seen() { if sed "s|[^ ]*ngpc_top/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "$SL.*z80_int_taken" "slang, a use before declaration in ngp_snd.sv"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/ngp_mixer.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "^Warning: found logic loop" "yosys, a combinational loop"
[ $fail = 0 ] && echo "ngpc_top: PASS" || { echo "ngpc_top: FAIL"; exit 1; }
