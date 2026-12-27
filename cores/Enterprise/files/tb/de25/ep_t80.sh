#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80 (every VHDL_FILE of de25/files_de25.qip) as GHDL's Verilog netlist OUT/t80.v, for ep_elab.sh and ep_machine.sh.
# FAILS on a latch, and unless rtl/cpu.v connects every port of T80pa by the name the VHDL gives it.
# usage: tb/de25/ep_t80.sh OUT   (needs GHDL)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/ep_t80.sh OUT}; rm -rf "${O:?}/ghdl"; mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
G="--std=93c -frelaxed -fsynopsys -fexplicit --workdir=$O/ghdl"      # VHDL-93: Enterprise_DE25.qsf sets no version
# shellcheck disable=SC2086
{ ghdl -a $G $F && ghdl --synth $G --out=verilog T80pa > "$O/t80.v"; } 2> "$O/t80.err" ||
	{ grep -A3 error "$O/t80.err"; echo "FAILED: ep_t80, GHDL"; exit 1; }
if grep -i latch "$O/t80.err"; then echo "FAILED: ep_t80, a latch in the T80"; exit 1; fi
python3 -B -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
t = open(O + '/t80.v').read()
t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t)          # GHDL 7's dotted names trip yosys-slang
m = re.search(r'(?mi)^module T80pa\b(.*?)\);', t, re.S)
if not m: sys.exit('FAILED: ep_t80, no T80pa in the netlist')
nl = {x.lower(): x for x in re.findall(r'(?:input|output)\s+(?:wire\s+)?(?:\[[^]]*\]\s*)?(\w+)', m.group(1))}
use = re.findall(r'\.(\w+)\s*\(', re.search(r'\nT80pa Cpu\s*\((.*?)\n\);', open('rtl/cpu.v').read().replace('\r', ''), re.S).group(1))
bad = [u for u in use if nl.get(u.lower()) != u]
if bad or len(use) != len(nl): sys.exit('FAILED: ep_t80, ports of T80pa: %s, not connected %s' % (bad, set(nl.values()) - set(use)))
open(O + '/t80.v', 'w').write('`begin_keywords "1364-2005"\n' + t + '\n`end_keywords\n')
PYEOF
