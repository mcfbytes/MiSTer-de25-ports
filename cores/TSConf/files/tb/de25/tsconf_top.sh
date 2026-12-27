#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as TSConf_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the T80 as
# GHDL's netlist (tsconf_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate, the RAM.
#   verilator   the whole design: any error, implicit net, missing module or port, or net with two drivers; in the core's own
#               Verilog also an undriven net, an open input, a latch, a loop, and a width that does not fit on a line of this port
#   slang       emu as IEEE 1800: use before declaration, a procedural assignment to a net
#   yosys       emu with the T80's netlist: every bit that has no driver, or two, and loops through modules
# tsconf_top_check.py judges; allowed is only what tb/de25/tsconf_top.allow names. No simulation is run.
# usage: tb/de25/tsconf_top.sh [F]   F: planted faults, each of which must fail with its own message (needs GHDL, Verilator 5,
# yosys with slang)   env: DE25_TB_OUT (default tb/out/de25), JOBS (of F, default 4)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/tsconf_top_faults; mkdir -p "$L"
	cat > "$L/list" <<'EOF'
no_declaration~IMPLICIT.*sdram_ready~TSConf.sv~/^wire sdram_ready;/d
late_use~slang .*'key_reset' used before~rtl/tsconf.v~0,/^  wire        key_reset;/{//d}; s/^  wire \[7:0\] key_scancode;/  wire key_reset;\n&/
no_driver~yosys .*gs_dram_do.* no driver~rtl/tsconf.v~s/\.port2_do(gs_dram_do),/.port2_do(),/
two_drivers~yosys .*conflicting.*LED_USER~TSConf.sv~s/^assign LED_USER .*/&\nassign LED_USER = ioctl_download;/
two_clocks~MULTIDRIVEN.*ce_28m_p~TSConf.sv~s/^always @(posedge fclk) t28 <= ~t28;/&\nalways @(posedge fclk) ce_28m_p <= 0;/
wrong_pin~PINNOTFOUND.*clk_ran~rtl/tsconf.v~s/\.clk_ph(clk_ram),/.clk_ran(clk_ram),/
open_pin~PINMISSING.*clk_ph~rtl/tsconf.v~/\.clk_ph(clk_ram),/d
narrow_net~gs_dram_do~rtl/tsconf.v~0,/^  wire \[15:0\] gs_dram_do;/s//  wire [14:0] gs_dram_do;/
latch~LATCH.*intctr\|yosys .*latch~rtl/z80/zint.v~s/^  always @(posedge clk)$/  always @*/
lost_enable~yosys .*fclk.* no driver~TSConf.sv~s/\.outclk_2(fclk),/.outclk_2(),/
loop~yosys .*loop~rtl/video/video_ts_render.v~s/^  wire tsr_rld = reset ? .*/  wire tsr_rld = reset ? 1'b0 : tsr_rld_r ^ (ts_we \& tsr_rld);/
net_in_always~slang .*cannot assign to a net~rtl/tsconf.v~s/^  assign RESET_OUT = ~rst_n;/&\n  always @(posedge clk) sdram_ready <= 0;/
EOF
	n=0
	while IFS='~' read -r x w f s; do
		( FAULT="$f~$s" DE25_TB_OUT=$L/$x sh tb/de25/tsconf_top.sh > "$L/$x.log" 2>&1 < /dev/null || true ) & n=$((n + 1))
		[ $((n % ${JOBS:-4})) != 0 ] || wait
	done < "$L/list"
	wait; bad=0
	while IFS='~' read -r x w f s; do
		if tail -1 "$L/$x.log" | grep -q '^tsconf_top: FAIL$' && grep -q "^FAIL.*\($w\)" "$L/$x.log"; then printf 'ok   %s: %s\n' "$x" "$(grep -m1 "^FAIL.*\($w\)" "$L/$x.log" | cut -c1-150)"
		else echo "FAIL $x: no message $w"; tail -5 "$L/$x.log"; bad=1; fi
	done < "$L/list"
	[ $bad = 0 ] && echo "tsconf_top faults: PASS ($n)" || { echo "tsconf_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/tsconf_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/tsconf_vhdl.sh "$O"
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"   # the framework's has one output
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('TSConf_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL tsconf_top: missing %s' % missing)
if os.environ.get('FAULT'):               # in a directory of its own: the file keeps its name
    f, ed = os.environ['FAULT'].split('~', 1)
    old = open(f, encoding='latin1', newline='').read().replace('\r', '')
    new = subprocess.run(['sed', ed], input=old, capture_output=True, text=True, check=True).stdout
    if new == old or f not in hdl: sys.exit('FAIL tsconf_top: the fault changes nothing')
    g = O + '/f/' + f
    os.makedirs(os.path.dirname(g), exist_ok=True); open(g, 'w').write(new)
    hdl = [g if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('tsconf_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
D=$(tr '\n' ' ' < "$O/defs"); I="-I$O -I. -Irtl -Isys/de25 -Isys"
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$D $I --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/tsconf_stubs.sv $(cat "$O/files") "$O/core.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
F="$(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv tb/de25/tsconf_stubs.sv $O/core.v"
# yosys-slang gives up at a register that an asynchronous reset leaves alone (turbosound.sv's ym_di): copies without the resets,
# for its check only. Drivers and loops are the same; the resets themselves come from registers but for resetter.v's
YF=
for x in $F; do
	case $x in rtl/*|*/f/rtl/*)
		sed -E 's/@ *\( *(posedge +[A-Za-z_]+) *(,| or) *(pos|neg)edge +[A-Za-z_]+ *\)/@(\1)/' "$x" > "$O/y.tmp"
		if ! cmp -s "$x" "$O/y.tmp"; then y=$O/y/${x##*/}; mkdir -p "$O/y"; mv "$O/y.tmp" "$y"; x=$y; fi;;
	esac
	YF="$YF $x"
done
[ "$(ls "$O/y" | wc -l)" = 18 ] || { echo "FAIL tsconf_top: $(ls "$O/y" | wc -l) files with asynchronous resets, not 18"; ls "$O/y"; }
S="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $D $I"
yosys -m slang -p "read_slang --ast-compilation-only $S $F" > "$O/slang.log" 2>&1 < /dev/null || true
yosys -m slang -p "read_slang --allow-use-before-declare --keep-hierarchy --blackboxed-module video_freak $S $YF; hierarchy; proc; check; flatten; check" \
	> "$O/yosys.log" 2>&1 < /dev/null || true
python3 -B tb/de25/tsconf_decl.py "$O/f" > "$O/decl.log" && d=0 || d=1; cat "$O/decl.log"
python3 -B -I tb/de25/tsconf_top_check.py "$O" && [ $d = 0 ] || { echo "tsconf_top: FAIL"; exit 1; }
echo "tsconf_top: PASS"
