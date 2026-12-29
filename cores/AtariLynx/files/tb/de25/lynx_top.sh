#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as AtariLynx_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL
# as GHDL netlists (lynx_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: an error, an implicit, undriven or multiply driven net is a failure anywhere; in the
#               core's own files also a truncation (a vector used as a condition apart) or a net
#               narrower than the output port that drives it
#   slang       AtariLynx.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a
#               procedural assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
# then planted faults in AtariLynx.sv, each of which must be seen
# usage: tb/de25/lynx_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/lynx_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/lynx_vhdl.sh "$O"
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
e = qfiles.parse('AtariLynx_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL lynx_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
print('lynx_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# An output port wider than its net is WIDTHEXPAND to Verilator. These hps_io ports only, with these widths, are taken
# narrow by the DE10's text too: the framework's bus has room for more than this core has files, options and buttons.
NARROW="AtariLynx\.sv:.*connection '(ioctl_addr' expects 27 .* 25 bits|ioctl_index' expects 16 .* 8 bits|status' expects 128 .* 64 bits|\
sd_buff_addr' expects 13 .* 8 bits|joystick_[0-3]' expects 32 .* 16 bits)"
NARROW=$(printf %s "$NARROW" | tr -d '\n')
# Names of the framework's own files (152b982) that are used before their declaration, by file and name.
FWDECL="sys/gamma_corr\.sv:[0-9]+: ERROR: identifier '(gamma|gamma_index)'|\
sys/hps_io\.sv:[0-9]+: ERROR: identifier '(AW|DW|VD|byte_cnt|fp_dout|gamma_en|vid_ccnt|vid_de_h|vid_de_v|vid_fclks|vid_hcnt|vid_htime|vid_int|vid_pix|vid_pixrep|vid_vcnt|vid_vtime|vid_vtime_hdmi)'|\
sys/hq2x\.sv:[0-9]+: ERROR: identifier '(AWIDTH|DWIDTH|nextpatt)'|\
sys/scandoubler\.v:[0-9]+: ERROR: identifier '(DWIDTH|hbo)'|\
sys/video_mixer\.sv:[0-9]+: ERROR: identifier '(DWIDTH)'"
FWDECL=$(printf %s "$FWDECL" | tr -d '\n')
# check NAME DIR: a file under DIR, if any, takes the place of the repository's. Sets bad to what is wrong.
check() {
	n=$1 d=$2 bad=
	while read -r f; do if [ -n "$d" ] && [ -f "$d/$f" ]; then echo "$d/$f"; else echo "$f"; fi; done < "$O/files" > "$O/files.$n"
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
		tb/de25/lynx_stubs.sv $(cat "$O/files.$n") "$O/LynxTop.v" "$O/ascal.v" > "$O/lint.$n.log" 2>&1 || true
	C='([^ ]*/)?(AtariLynx\.sv|LynxTop\.v|rtl/[a-z_0-9]*\.s?v):'
	bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|UNDRIVEN|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.$n.log" || true
		grep -E "^%Warning-WIDTHTRUNC: $C" "$O/lint.$n.log" | grep -vE "Logical operator (LOGNOT|LOGOR|LOGAND|COND) expects 1 bit" || true
		grep -E "^%Warning-WIDTHEXPAND: $C.* Output port connection" "$O/lint.$n.log" | grep -vE "$NARROW" || true)
	grep -q '^%Warning' "$O/lint.$n.log" || bad="verilator said nothing: $(tail -3 "$O/lint.$n.log")"
	# slang: a name used before its declaration is a failure, but for the framework's own in FWDECL
	sl "" "slang_decl.$n.log"
	grep -q 'SLANG frontend' "$O/slang_decl.$n.log" || bad="$bad slang did not run: $(tail -3 "$O/slang_decl.$n.log")"
	bad="$bad$(grep 'ERROR: ' "$O/slang_decl.$n.log" | grep -vE "^($FWDECL) used before its declaration|^ERROR: Design elaboration failed" || true)"
	sl --allow-use-before-declare "slang.$n.log"
	bad="$bad$(grep -iE '(^|: )error: ' "$O/slang.$n.log" || true)"
	grep -q 'Build succeeded' "$O/slang.$n.log" || bad="$bad slang did not finish"
}
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/files.$n") tb/de25/lynx_stubs.sv $O/LynxTop.v" > "$O/$2" 2>&1 || true
}
fail=0
check main ""
echo "verilator: $(grep -c '^%Warning' "$O/lint.main.log" || true) warnings, $(grep -c '^%Error' "$O/lint.main.log" || true) errors; in the core's Verilog:"
sed -nE 's/^%Warning-([A-Z]*): (AtariLynx\.sv|rtl\/|de25\/rtl\/).*/\1/p' "$O/lint.main.log" | sort | uniq -c
echo "slang: $(grep -c 'Warning' "$O/slang.main.log" || true) warnings"
[ -z "$bad" ] || { echo "FAIL lynx_top:"; echo "$bad" | head -40; fail=1; }
fault() {   # NAME WHAT SED WANT: a change to AtariLynx.sv and what must be said about it
	mkdir -p "$O/fault"
	sed -e "$3" AtariLynx.sv > "$O/fault/AtariLynx.sv"
	cmp -s AtariLynx.sv "$O/fault/AtariLynx.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	check "$1" "$O/fault"
	if echo "$bad" | grep -qE "$4"; then echo "ok   fault $1 ($2) is seen"
	else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault undriven "nothing drives statusUpdate" 's/\.statusUpdate *(statusUpdate *)/.statusUpdate()/' 'UNDRIVEN.*statusUpdate'
fault undecl "a name declared after its use" '/^reg  \[13:0\] px_addr;/d; s/^reg signed \[3:0\] HShift;/&\nreg [13:0] px_addr;/' "px_addr.* before its declaration"
fault implicit "a misspelt net in a port" 's/\.clk_sdram(clk_ram)/.clk_sdram(clk_rom)/' 'clk_rom'
fault narrow "pixel_addr a bit short" 's/^wire \[13:0\] pixel_addr;/wire [12:0] pixel_addr;/' 'WIDTHEXPAND.*pixel_addr'
fault twice "px_addr driven twice" 's/^assign VGA_SL = sl\[1:0\];/&\nalways @(posedge clk_ram) px_addr <= 0;/' 'MULTIDRIVEN.*px_addr'
[ $fail = 0 ] && echo "lynx_top: PASS" || { echo "lynx_top: FAIL"; exit 1; }
