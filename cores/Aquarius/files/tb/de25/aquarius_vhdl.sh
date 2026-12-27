#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) as one Verilog file for the benches: OUT/core.v, GHDL's
# netlists of the five entities the Verilog instantiates, each under a wrapper with the VHDL text's names and port names.
# usage: tb/de25/aquarius_vhdl.sh OUT   (needs GHDL)   env: AQ_VHD_DIR, a directory whose *_a5.vhd are read in place of de25/rtl/'s;
# AQ_VHD_DEFAULTS=1, the wrappers keep the VHDL inputs' defaults, as upstream's text needs (the DE25's ties every input)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/aquarius_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip)
V=${AQ_VHD_DIR:-de25/rtl}
F=$(for f in $F; do if [ -f "$V/${f##*/}" ]; then echo "$V/${f##*/}"; else echo "$f"; fi; done)
G="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
for u in T80s main_rom char_rom Pla1 PS2_to_matrix; do
	# shellcheck disable=SC2086
	ghdl --synth $G --out=verilog $u > "$O/$u.nl.v" 2> "$O/$u.err" && [ -s "$O/$u.nl.v" ] ||
		{ grep -A3 error "$O/$u.err"; echo "aquarius_vhdl: FAIL $u"; exit 1; }
done
python3 -I - "$O" "$V" <<'PYEOF'
import os, re, sys
O, V = sys.argv[1:]
SRC = {'T80s': 'T80s_a5', 'main_rom': 'main_rom_a5', 'char_rom': 'char_rom_a5', 'Pla1': 'Pla1_a5', 'PS2_to_matrix': 'PS2_to_matrix_a5'}
out, seen = [], set()
for u, f in SRC.items():
    v = re.sub(r'--[^\n]*', '', open('%s/%s.vhd' % (V if os.path.exists('%s/%s.vhd' % (V, f)) else 'de25/rtl', f), encoding='latin1').read())
    ent = re.search(r'(?is)\bentity\s+%s\s+is\b(.*?)\bend\b' % u, v).group(1)
    ports = re.findall(r'(?i)(\w+)\s*:\s*(in|out)\s+std_logic(?:_vector\s*\(\s*(\d+)\s+downto\s+(\d+)\s*\))?(?:\s*:=\s*\'([01])\')?', ent)
    n = open('%s/%s.nl.v' % (O, u)).read()
    m = re.search(r'(?im)^module\s+(%s)\b(.*?);' % u, n, re.S)
    if not m or not ports: sys.exit('aquarius_vhdl: FAIL no module %s in its netlist' % u)
    have = {x.lower(): x for x in re.findall(r'(\w+)\s*(?=[,)])', m.group(2))}
    lost = [p[0] for p in ports if p[0].lower() not in have]
    if lost: sys.exit('aquarius_vhdl: FAIL %s: no port %s in the netlist' % (u, lost))
    n = n[:m.start(1)] + u + '_nl' + n[m.end(1):]
    # registers without a VHDL initial value start at 0, as the device powers up (ALLOW_POWER_UP_DONT_CARE OFF); don't-cares are 0
    n = re.sub(r'(?m)^( *reg +(?:\[[^\]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', n)
    n = re.sub(r"(\d+)'b[Xx]\b", r"\1'b0", n)
    for x in re.findall(r'(?m)^module\s+(\w+)', n):
        if x in seen: sys.exit('aquarius_vhdl: FAIL module %s twice' % x)
        seen.add(x)
    w = lambda p: '[%d:0] ' % (int(p[2]) - int(p[3])) if p[2] else ''
    dv = lambda p: " = 1'b" + p[4] if p[4] and os.environ.get('AQ_VHD_DEFAULTS') else ''
    out.append(n + '\nmodule %s(\n\t%s\n);\n%s_nl n(%s);\nendmodule\n' % (u,
        ',\n\t'.join('%s wire %s%s%s' % ('input ' if p[1].lower() == 'in' else 'output', w(p), p[0], dv(p)) for p in ports), u,
        ', '.join('.%s(%s)' % (have[p[0].lower()], p[0]) for p in ports)))
open(O + '/core.v', 'w').write('\n'.join(out))
PYEOF
echo "aquarius_vhdl: $O/core.v $(wc -l < "$O/core.v") lines"
