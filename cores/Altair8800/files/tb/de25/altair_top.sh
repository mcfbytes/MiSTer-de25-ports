#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Altair8800_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a
# GHDL netlist with the build's generics, stand-ins for the HPS, the PLLs, the clock gate and altera_syncram.
# altair_top.py reads that text with Verilator, slang (Quartus Prime Pro's rules) and yosys (drivers, latches, loops), and
# judges what they say against altair_top.allow. With F it also plants faults in copies; each must be named.
# usage: tb/de25/altair_top.sh [F]   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/altair_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL, and the core's with two
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign {outclk_0, outclk_1, locked} = {{2{refclk & ~rst}}, ~rst};
endmodule
EOF
python3 -B -I - "$O" <<'EOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Altair8800_DE25.qsf')
hdl = [os.path.normpath(x.value) for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL altair_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
import re, shutil
own = re.compile(r'^(Altair8800\.sv|rtl/|de25/rtl/)')
shutil.rmtree(O + '/src', ignore_errors=True)
for f in filter(own.match, hdl):                        # copies, so that a fault can be planted in them
    os.makedirs(os.path.dirname(O + '/src/' + f), exist_ok=True)
    shutil.copy(f, O + '/src/' + f)
m = re.search(r'module altera_syncram .*?\n\);', open('tb/de25/altair_models.sv').read(), re.S)[0]
open(O + '/rambox.sv', 'w').write('(* blackbox *) ' + m + '\nendmodule\n')
open(O + '/files', 'w').write('\n'.join(O + '/src/' + f if own.match(f) else f for f in hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('altair_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
EOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
python3 -B -I tb/de25/altair_top.py "$O" ${1:+"$1"}
