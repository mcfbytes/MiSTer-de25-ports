#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core as Apple-I_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py),
# the framework's bench stubs for the IP, and sys/ascal.vhd as GHDL's netlist. Verilator lints it all, slang and yosys
# read emu for late-declared and doubly driven nets, and planted faults must be named (tb/de25/apple1_elab.py). Only
# what tb/de25/apple1_elab.allow lists passes. Nothing is simulated.
# usage: tb/de25/apple1_elab.sh   (needs verilator 5, GHDL 4 and yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "apple1_elab.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/apple1_elab; rm -rf "$O"; mkdir -p "$O"
# the build writes it in the root; one left in boards/MiSTer by a DE10 build would be read first (de25/NOTES.md)
[ ! -e boards/MiSTer/build_id.v ] || { echo "FAIL apple1_elab: delete boards/MiSTer/build_id.v" >&2; exit 1; }
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --workdir="$O" --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" ||
	{ cat "$O/ascal.err"; echo "FAILED: apple1_elab, ascal"; exit 1; }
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
e = qfiles.parse('Apple-I_DE25.qsf')
defs = [x.value for x in e if x.kind == 'VERILOG_MACRO']
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
assert not missing, missing
assert 'boards/MiSTer/Apple-I.sv' in hdl and 'de25/de25_top.sv' in hdl, 'file lists not read'
bench = ['tb/de25/de25_stubs.sv', O + '/wrap.sv', O + '/ascal_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + hdl) + '\n')
print('apple1_elab: %d macros, %d files' % (len(defs), len(hdl)))
PYEOF
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -I. -I"$O" -Isys/de25 -Isys \
	--top-module de25_top -f "$O/elab.f" > "$O/lint.log" 2>&1 || rc=$?
echo "apple1_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
bad=0
for s in judge emu faults; do python3 -B -I tb/de25/apple1_elab.py $s "$O" || bad=1; done
[ $bad = 0 ] && echo "PASSED: apple1_elab" || { echo "FAILED: apple1_elab"; exit 1; }
