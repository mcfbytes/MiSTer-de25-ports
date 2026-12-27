#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) for the benches: GHDL analyses it and writes OUT/core.v, a
# netlist of T80pa under a wrapper with the VHDL's own port names. Define JUP_DE10 for the wrapper to put the VHDL
# defaults on the four inputs that upstream's ace.sv leaves open. This is also the syntax check of the _a5 copies.
# usage: tb/de25/jupiter_vhdl.sh OUT   (needs GHDL 4 or newer)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/jupiter_vhdl.sh OUT}
python3 -B tb/de25/t80_vhdl.py
rm -rf "${O:?}/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$F" | wc -w)" = 5 ] || { echo "jupiter_vhdl: FAIL, not five VHDL files: $F"; exit 1; }
G="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog T80pa > "$O/core.v" 2> "$O/core.err" ||
	{ grep -A3 error "$O/core.err"; echo "jupiter_vhdl: FAIL"; exit 1; }
python3 -I - "$O/core.v" <<'PYEOF'
import re, sys
p = sys.argv[1]; t = open(p).read()
m = re.search(r'(?mi)^module t80pa\b(.*?)\);', t, re.S)
if not m: sys.exit('jupiter_vhdl: FAIL no module T80pa in the netlist')
# GHDL may write names in lower case, and `do` and `reg` escaped: the netlist's spelling of each port, by its plain name
nl = {x.lower(): (e + x + ' ' if e else x) for e, x in
      re.findall(r'(?:input|output)\s+(?:wire\s+)?(?:\[[^]]*\]\s*)?(\\?)(\w+)', m.group(1))}
t = t[:m.start()] + re.sub(r'(?i)^module t80pa\b', 'module t80pa_nl', m.group(0)) + t[m.end():]
# registers without a VHDL initial value start at 0, as the device powers up (ALLOW_POWER_UP_DONT_CARE OFF); don't-cares are 0
t = re.sub(r'(?m)^( *reg +(?:\[[^]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', t)
t = re.sub(r"(\d+)'b[Xx]+\b", r"\1'b0", t)
vhd = re.sub(r'--[^\n]*', '', open('de25/rtl/T80pa_a5.vhd').read())
ent = re.search(r'entity T80pa is(.*?)end T80pa;', vhd, re.S).group(1)
ports = re.findall(r'(\w+)\s*:\s*(in|out)\s+std_logic(?:_vector\s*\(\s*(\d+)\s+downto\s+0\s*\))?', ent)
if sorted(n.lower() for n, _, _ in ports) != sorted(nl): sys.exit('jupiter_vhdl: FAIL the netlist has other ports')
OPEN = {'CEN_n': "1'b1", 'NMI_n': "1'b1", 'BUSRQ_n': "1'b1", 'OUT0': "1'b0"}
def con(fixed):
    return ',\n'.join('\t.%s(%s)' % (nl[n.lower()], OPEN[n] if fixed and n in OPEN else n) for n, _, _ in ports)
t += 'module T80pa (\n' + ',\n'.join('\t%sput wire %s%s' % (d, '[%s:0] ' % w if w else '', n) for n, d, w in ports) + '\n);\n'
t += '`ifdef JUP_DE10\nt80pa_nl nl (\n' + con(True) + '\n);\n`else\nt80pa_nl nl (\n' + con(False) + '\n);\n`endif\nendmodule\n'
open(p, 'w').write(t)
print('jupiter_vhdl: %s, %d lines, %d ports' % (p, t.count('\n'), len(ports)))
PYEOF
