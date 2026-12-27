#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) for the benches: GHDL analyses it and writes OUT/core.v, a
# netlist of T80pa (Mode 0, the only one here: the main CPU and General Sound's) under a wrapper with the VHDL's port names.
# usage: tb/de25/tsconf_vhdl.sh OUT   (needs GHDL 4 or newer)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/tsconf_vhdl.sh OUT}
rm -rf "${O:?}/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$F" | wc -w)" = 6 ] || { echo "tsconf_vhdl: FAIL, not six VHDL files: $F"; exit 1; }
G="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog T80pa > "$O/core.v" 2> "$O/core.err" ||
	{ grep -A3 error "$O/core.err"; echo "tsconf_vhdl: FAIL"; exit 1; }
python3 -I - "$O/core.v" <<'PYEOF'
import re, sys
p = sys.argv[1]; t = open(p).read()
m = re.search(r'(?mi)^module t80pa\b(.*?)\);', t, re.S)
if not m: sys.exit('tsconf_vhdl: FAIL no module T80pa in the netlist')
# GHDL may write names in lower case, and `do` and `reg` escaped: the netlist's spelling of each port, by its plain name
nl = {x.lower(): (e + x + ' ' if e else x) for e, x in
      re.findall(r'(?:input|output)\s+(?:wire\s+)?(?:\[[^]]*\]\s*)?(\\?)(\w+)', m.group(1))}
t = t[:m.start()] + re.sub(r'(?i)^module t80pa\b', 'module t80pa_nl', m.group(0)) + t[m.end():]
# registers without a VHDL initial value start at 0, as the device powers up (ALLOW_POWER_UP_DONT_CARE OFF); don't-cares are 0
t = re.sub(r'(?m)^( *reg +(?:\[[^]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', t)
t = re.sub(r"(\d+)'b[Xx]+\b", r"\1'b0", t)
vhd = re.sub(r'--[^\n]*', '', open('rtl/T80/T80pa.vhd').read())
ent = re.search(r'entity T80pa is(.*?)end T80pa;', vhd, re.S).group(1)
ports = re.findall(r'(\w+)\s*:\s*(in|out)\s+std_logic(?:_vector\s*\(\s*(\d+)\s+downto\s+0\s*\))?', ent)
if sorted(n.lower() for n, _, _ in ports) != sorted(nl): sys.exit('tsconf_vhdl: FAIL the netlist has other ports')
t += 'module T80pa (\n' + ',\n'.join('\t%sput wire %s%s' % (d, '[%s:0] ' % w if w else '', n) for n, d, w in ports) + '\n);\n'
t += 't80pa_nl nl (\n' + ',\n'.join('\t.%s(%s)' % (nl[n.lower()], n) for n, _, _ in ports) + '\n);\nendmodule\n'
open(p, 'w').write(t)
print('tsconf_vhdl: %s, %d lines, %d ports' % (p, t.count('\n'), len(ports)))
PYEOF
