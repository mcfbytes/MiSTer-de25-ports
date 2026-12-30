#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as irobot_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; ascal as a GHDL
# netlist; tb/de25/de25_stubs.sv for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a latch, a loop, an open input or a width that does not fit
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
#   check       emu's netlist (yosys): a used bit without a driver, a bit with two, a loop
# irobot_top.allow holds what is allowed, with the reasons. F: planted faults, each of which must be found.
# usage: tb/de25/irobot_top.sh [F]   (GHDL, Verilator 5, yosys with slang on PATH)   env: DE25_TB_OUT, FAULT (FILE|SED)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	bad=0; L=${DE25_TB_OUT:-tb/out/de25}/irobot_top_f; mkdir -p "$L"
	while IFS='~' read -r n w f; do
		if FAULT=$f DE25_TB_OUT=$L/$n sh tb/de25/irobot_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "^FAIL .*$w" "$L/$n.log"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done <<'EOF'
late~shared_dout.* used before~rtl/irobot_board.sv|s/^	logic\[7:0\]shared_dout;   .*//;s/^	logic\[7:0\]comm_cpu_dout,/	logic[7:0]shared_dout,comm_cpu_dout,/
undriven~clk_56m.*no driver~Arcade-I-Robot.sv|s/\.outclk_1(clk_56m)/.outclk_1()/
doubled~conflicting drivers.*(AUDIO_S|LED_DISK)~Arcade-I-Robot.sv|s/^	assign AUDIO_S = 1'b1;/&assign AUDIO_S = CLK_50M;/
open~(PINMISSING|PINCONNECTEMPTY).*'ce_q'~rtl/cpu/irobot_cpu_board.sv|s/\.ce_e(ce_e), \.ce_q(ce_q),$/.ce_e(ce_e),/
cut~WIDTH~Arcade-I-Robot.sv|s/^	wire \[7:0\]  core_red, core_green, core_blue;/	wire [6:0]  core_red, core_green, core_blue;/
latch~(LATCH|found logic loop)~rtl/video/icy.sv|s/fb_we=0;fb_addr=0;fb_data=0;$/fb_we=0;fb_data=0;/
EOF
	[ $bad = 0 ] && echo "PASSED: irobot_top faults, 6 found" || { echo "FAILED: irobot_top faults"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/irobot_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('irobot_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL irobot_top: missing %s' % missing)
if os.environ.get('FAULT'):
    f, s = os.environ['FAULT'].split('|', 1)
    import subprocess
    new = subprocess.run(['sed', s, f], capture_output=True, text=True, check=True).stdout
    if new == open(f).read(): sys.exit('FAIL irobot_top: the fault changes nothing')
    os.makedirs(O + '/plant/' + os.path.dirname(f), exist_ok=True)
    open(O + '/plant/' + f, 'w').write(new)
    hdl = [O + '/plant/' + f if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('irobot_top: %d Verilog files, macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
# the stand-in for the core's PLL has one output, and there is none for a second PLL behind it: here is what make-ip.sh writes
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/stubs.sv"
cat >> "$O/stubs.sv" <<'EOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk, outclk_1 = refclk, locked = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire locked);
assign outclk_0 = refclk, locked = permit_cal & ~rst;
endmodule
EOF
INC="-I$O -I. -Irtl -Isys/de25 -Isys"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" \
	$(cat "$O/files") "$O/ascal.v" > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") $O/stubs.sv"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
# yosys does not take sys/video_freak.sv's one blocking assignment to hinteger, which nothing reads in that clock: a copy has it non-blocking
sed 's/hinteger = mul_res/hinteger <= mul_res/' sys/video_freak.sv > "$O/video_freak.sv"
all=$(echo "$all" | sed "s| sys/video_freak.sv | $O/video_freak.sv |")
yosys -m slang -p "read_slang --allow-use-before-declare --keep-hierarchy $all; proc; check; tee -o $O/latch.log dump t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
python3 -B -I tb/de25/irobot_top.py "$O"
