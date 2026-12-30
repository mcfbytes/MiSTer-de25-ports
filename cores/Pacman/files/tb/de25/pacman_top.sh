#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Pacman_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; ascal and the core's VHDL
# as GHDL netlists; tb/de25/de25_stubs.sv for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's Verilog also an
#               undriven net, a latch, a loop, an open input or a width that does not fit
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
#   check       emu's netlist (yosys): a used bit without a driver, a bit with two, a loop
# pacman_top.allow holds what is allowed, with the reasons. F: planted faults, each of which must be found.
# usage: tb/de25/pacman_top.sh [F]   (GHDL, Verilator 5, yosys with slang on PATH)   env: DE25_TB_OUT, FAULT (FILE|SED)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	bad=0; L=${DE25_TB_OUT:-tb/out/de25}/pacman_top_f; mkdir -p "$L"
	while IFS='~' read -r n w f; do
		if FAULT=$f DE25_TB_OUT=$L/$n sh tb/de25/pacman_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "^FAIL .*$w" "$L/$n.log"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done <<'EOF2'
late~clk_sys.* used before~Arcade-Pacman.sv|s/^wire clk_sys, clk_vid;/wire clk_vid;/;s/^reg ce_6m;/wire clk_sys;\n&/
undriven~hs_data_in.*(no driver|UNDRIVEN)~Arcade-Pacman.sv|s/\.data_to_ram(hs_data_in),/.data_to_ram(),/
doubled~(conflicting drivers|driven).*(AUDIO_S|LED_DISK)~Arcade-Pacman.sv|s/^assign AUDIO_S = mod_van;/&\nassign AUDIO_S = CLK_50M;/
open~(PINMISSING|PINCONNECTEMPTY).*'wren_b'~de25/rtl/pacman_ram_a5.sv|s/took <= enable_b; held/took <= 1'b0; held/;s/\.wren_b(wren_b \& enable_b), /.wren_b(), /
EOF2
	[ $bad = 0 ] && echo "PASSED: pacman_top faults, 4 found" || { echo "FAILED: pacman_top faults"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/pacman_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
sh tb/de25/pacman_net.sh de25 "$O"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Pacman_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL pacman_top: missing %s' % missing)
if os.environ.get('FAULT'):
    f, s = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', s, f], capture_output=True, text=True, check=True).stdout
    if new == open(f).read(): sys.exit('FAIL pacman_top: the fault changes nothing')
    os.makedirs(O + '/plant/' + os.path.dirname(f), exist_ok=True)
    open(O + '/plant/' + f, 'w').write(new)
    hdl = [O + '/plant/' + f if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('pacman_top: %d Verilog files, macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
# the stand-in for the core's PLL has one output and no permit_cal: this core's has two and one
sed '/^module de25_pll_core/,/^endmodule/{s/input wire rst, output wire outclk_0,/input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,/;s/^assign locked   = 1.b1;/assign locked = 1'"'"'b1, outclk_1 = refclk;/}' tb/de25/de25_stubs.sv > "$O/stubs.sv"
grep -q '^module de25_pll_core.*permit_cal.*outclk_1' "$O/stubs.sv" || { echo "FAIL pacman_top: de25_pll_core's stand-in was not found"; exit 1; }
INC="-I$O -I. -Irtl -Isys/de25 -Isys"
EXT="tb/de25/pacman_models.sv $O/pacman_de25.v $O/ascal.v"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" \
	$(cat "$O/files") $EXT > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") tb/de25/pacman_models.sv $O/pacman_de25.v $O/stubs.sv"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
# yosys does not take sys/video_freak.sv's one blocking assignment to hinteger, which nothing reads in that clock: a copy has it non-blocking
sed 's/hinteger = mul_res/hinteger <= mul_res/' sys/video_freak.sv > "$O/video_freak.sv"
all=$(echo "$all" | sed "s| sys/video_freak.sv | $O/video_freak.sv |")
yosys -m slang -p "read_slang --allow-use-before-declare --keep-hierarchy $all; proc; check; tee -o $O/latch.log dump t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
python3 -B -I tb/de25/pacman_top.py "$O"
