#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Enterprise_DE25.qsf builds it: its macros and file list (de25/tools/qfiles.py), the T80 and ascal as
# GHDL's netlists, stand-ins for the HPS, the PLLs, the clock gate and altera_syncram. ep_elab.py reads that text with Verilator,
# slang (Quartus Prime Pro's rules) and yosys and judges what they say of the core's files against ep_elab.allow.
# With F it also plants faults in copies of the text; each must be named by the message it should cause. Nothing is simulated.
# It needs the framework's sys/sd_card.sv for this board (C21): the old one's altsyncram is unknown here.
# usage: tb/de25/ep_elab.sh [F]   (needs GHDL, Verilator 5, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ep_elab
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "ep_elab.sh: needs $t" >&2; exit 2; }; done
mkdir -p "$O"; O=$(cd "$O" && pwd); rm -rf "${O:?}/src"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
sh tb/de25/ep_t80.sh "$O"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Enterprise_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAILED: ep_elab, missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
out = []
for f in hdl:                                   # copies of the core's files, so that a fault keeps the file's name
    if not f.startswith('sys/') and f != 'de25/de25_top.sv':
        d = os.path.join(O, 'src', f)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        open(d, 'w', encoding='utf-8').write(open(f, encoding='utf-8').read())
        f = d
    out.append(f)
open(O + '/files', 'w').write('\n'.join(out) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
# the framework's one-output de25_pll_core becomes this core's, and the video clock's PLL joins it
s, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', open('tb/de25/de25_stubs.sv').read(), flags=re.M | re.S)
if n != 1: sys.exit('FAILED: ep_elab, de25_stubs.sv has another de25_pll_core')
open(O + '/stubs.sv', 'w').write(s)
print('ep_elab: %d Verilog files, %d of the core; %d VHDL files; macros %s' % (len(out), sum('/src/' in f for f in out),
      sum(x.kind == 'VHDL_FILE' for x in e), ' '.join(mac)))
PYEOF
python3 -B -I tb/de25/ep_elab.py "$O" ${1:+"$1"}
