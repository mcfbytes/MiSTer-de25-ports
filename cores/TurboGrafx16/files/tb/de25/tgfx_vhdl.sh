#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (de25/files_de25.qip's list, in its order) as one Verilog netlist for the benches: OUT/pce_top.v, and
# OUT/palette.v (tgfx_palette_rom). The SystemVerilog modules it uses (tgfx_a5_*, CODES, ARCADE_CARD) stay instances.
# Every VHDL file is read as the build reads it, by GHDL 7 (5.0.1 leaves Verilog keywords as names). Usage: tb/de25/tgfx_vhdl.sh OUT   (needs GHDL)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/tgfx_vhdl.sh OUT}
rm -rf "$O/ghdl" && mkdir -p "$O/ghdl"
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/\1/p' de25/files_de25.qip |
	sed 's#^#de25/#')
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $F
for u in pce_top:pce_top tgfx_palette_rom:palette; do
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog ${u%%:*} > "$O/${u#*:}.v" 2> "$O/${u#*:}.err" ||
		{ grep -A3 'error' "$O/${u#*:}.err"; echo "tgfx_vhdl: FAIL ${u%%:*}"; exit 1; }
	[ -s "$O/${u#*:}.v" ] || { grep -A3 'error' "$O/${u#*:}.err"; echo "tgfx_vhdl: FAIL ${u%%:*}"; exit 1; }
done
# each .mif the netlists name becomes a $readmemh file, as Quartus's ram_init_file loads it
python3 -I - "$O" pce_top.v palette.v <<'PYEOF'
import os, re, sys
O = sys.argv[1]
def mif(path, dst):
    depth, words, body = 0, {}, False
    for l in open(path):
        l = l.split('--')[0].strip().rstrip(';').strip(); u = l.upper()
        if not body:
            if u.startswith('DEPTH'): depth = int(u.split('=')[1])
            body = body or 'BEGIN' in u
        elif ':' in l:
            a, v = l.split(':'); words[int(a, 16)] = int(v, 16)
    open(dst, 'w').write(''.join('%x\n' % words[k] for k in range(depth)))
for f in sys.argv[2:]:
    t = open(os.path.join(O, f)).read()
    def sub(m):
        h = os.path.join(O, re.sub(r'\W', '_', m.group(1)) + '.hex'); mif(m.group(1), h)
        return m.group(0) + '\n  initial $readmemh("%s", %s);' % (h, m.group(2))
    t, n = re.subn(r'\(\* ram_init_file="([^"]+)" \*\) reg \[[^\]]+\] (\w+)\[\d+:0\] ;', sub, t)
    if n < 2: sys.exit('tgfx_vhdl.sh: %s has %d init files' % (f, n))
    t = t.replace('module pce_top\n', 'module pce_top #(parameter LITE = 0)\n')   # TurboGrafx16.sv sets it; the netlist is LITE 0's
    open(os.path.join(O, f), 'w').write(t)
PYEOF
echo "tgfx_vhdl: $O/pce_top.v $(wc -l < "$O/pce_top.v") lines"
