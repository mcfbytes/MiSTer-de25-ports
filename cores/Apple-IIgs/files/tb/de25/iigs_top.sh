#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Apple-IIgs_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the scaler as
# a GHDL netlist, stand-ins for the HPS, the PLLs and the clock gate. No simulation. iigs_top.py reads that text with
# Verilator, slang (Quartus Prime Pro's rules) and yosys, and judges what they say against iigs_top.allow.
# With F it also plants faults in copies of the text; each must be named by the message it should cause.
# usage: tb/de25/iigs_top.sh [F]   (needs GHDL, Verilator 5, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "iigs_top: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/iigs_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
sh de25/chr_mem.sh
# the framework's stand-ins, less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOS'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, outclk_1, outclk_2, outclk_3, locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3} = {4{refclk & ~rst}};
assign locked   = ~rst;
endmodule
EOS
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Apple-IIgs_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL iigs_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
# The core picks simulation models under VERILATOR, which Verilator always defines: read copies that ask for another name
for f in hdl:
    if f.startswith('sys/') or f == 'de25/de25_top.sv': continue
    d = os.path.join(O, 'src', f)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    t = open(f, encoding='latin-1', newline='').read()
    t = t.replace('VERILATOR', 'IIGS_VERILATOR_OFF').replace('verilator lint_off', 'lint_off')     # nothing is hidden from the judge
    open(d, 'w', encoding='latin-1', newline='').write(t)
hdl = [f if f.startswith('sys/') or f == 'de25/de25_top.sv' else O + '/src/' + f for f in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('iigs_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
python3 -B -I tb/de25/iigs_top.py "$O" ${1:+"$1"}
