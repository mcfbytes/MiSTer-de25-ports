#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core as PDP1_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py),
# the framework's bench stubs for the IP, and sys/ascal.vhd as GHDL's netlist. pdp1_elab.py reads that with Verilator, slang
# and yosys: an implicit, undriven, multiply driven, truncated, late-declared or wrongly assigned net, an open input, a latch
# or a loop in the core fails, except those in tb/de25/pdp1_elab.allow. With F it also plants faults; each must be named.
# usage: tb/de25/pdp1_elab.sh [F]   (needs Verilator 5, GHDL, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "pdp1_elab.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/pdp1_elab; rm -rf "$O"; mkdir -p "$O"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" ||
	{ cat "$O/ascal.err"; echo "FAILED: pdp1_elab, ascal"; exit 1; }
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
# ascal's netlist has no parameters: a wrapper takes the instance's
s = open(O + '/ascal_nl.v').read()
s, n = re.subn(r'(?im)^module\s+\\?ascal\b', 'module ascal_nl', s, count=1)
assert n == 1, 'ascal'
open(O + '/ascal_nl.v', 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
p = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % x for x in p), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n) for _, _, n in p), 'endmodule']
open(O + '/wrap.sv', 'w').write('\n'.join(w) + '\n')
e = qfiles.parse('PDP1_DE25.qsf')
defs = [x.value for x in e if x.kind == 'VERILOG_MACRO']
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
assert not missing, missing
assert 'PDP1.sv' in hdl and 'de25/de25_top.sv' in hdl, 'file lists not read'
bench = ['tb/de25/de25_stubs.sv', 'tb/de25/pdp1_models.sv', O + '/wrap.sv', O + '/ascal_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/bench', 'w').write('\n'.join(bench) + '\n')
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + d for d in defs) + '\n')
print('pdp1_elab: %d macros, %d files' % (len(defs), len(hdl)))
PYEOF
python3 -B -I tb/de25/pdp1_elab.py "$O" ${1:+"$1"}
