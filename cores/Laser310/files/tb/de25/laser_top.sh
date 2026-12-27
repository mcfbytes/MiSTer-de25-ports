#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Laser310_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the T80 as
# GHDL's netlist (laser_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate, the RAM.
# laser_top.py reads that text with Verilator, slang (Quartus Prime Pro's rules) and yosys, and judges what they say against
# laser_top.allow. With F it also plants faults in copies of the text; each must be named by the message it should cause.
# The core's Verilog is laser_vhdl.sh's copies in OUT/src, line for line the same text.
# usage: tb/de25/laser_top.sh [F]   (needs GHDL, Verilator 5, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/laser_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/laser_vhdl.sh "$O"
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
e = qfiles.parse('Laser310_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL laser_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
hdl = [f for f in hdl if f.startswith('sys/') or f == 'de25/de25_top.sv'] + open(O + '/src.f').read().split()
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('laser_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
python3 -B -I tb/de25/laser_top.py "$O" ${1:+"$1"}
