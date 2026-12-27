#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/tgfx_ram_a5.{sv,vhd}, one case per shape the core uses, against Intel's altsyncram model
# (tgfx_ram_tb.sv), and checks that the .mif paths of the VHDL are files here.
# usage: tb/de25/tgfx_ram.sh ALTERA_MF_V [CLOCKS]   (altera_mf.v: Intel's simulation library, not in this repository)
# Needs iverilog and GHDL. env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/tgfx_ram.sh ALTERA_MF_V [CLOCKS]}
out=$(mktemp -d "${TMPDIR:-/tmp}/tgfx_ram.XXXXXX"); trap 'rm -rf "$out"' EXIT
for m in $(grep -o '"[^" ]*\.mif"' de25/rtl/tgfx_ram_a5.vhd | tr -d '"' | grep -v '^huc6260\|^HUC6280'); do
	[ -f "$m" ] || { echo "FAIL: $m in tgfx_ram_a5.vhd is not a file"; exit 1; }
done
ghdl -a --std=08 --workdir="$out" de25/rtl/tgfx_ram_a5.vhd
while read -r name ent gens; do
	gargs=; for g in $gens; do gargs="$gargs -g$g"; done
	# shellcheck disable=SC2086
	ghdl --synth --std=08 --workdir="$out" --out=verilog $gargs "$ent" > "$out/$name.v" 2> "$out/$name.err" || { cat "$out/$name.err"; exit 1; }
	sed -i "s/^module $ent\$/module dut_$name/" "$out/$name.v"
done <<'LIST'
vram    dpram addr_width=15 data_width=16
ram     dpram addr_width=15 data_width=8
sat     dpram addr_width=8 data_width=16
sprbuf  dpram addr_width=9 data_width=9
adpcm   dpram addr_width=17 data_width=4
colour  dpram addr_width=9 data_width=9 mem_init_file=huc6260_palette_init.mif
voltab  dpram addr_width=12 data_width=24 mem_init_file=HUC6280/voltab.mif
backram dpram_difclk addr_width_a=11 data_width_a=8 addr_width_b=10 data_width_b=16
mb128   dpram_difclk addr_width_a=20 data_width_a=1 addr_width_b=16 data_width_b=16
LIST
# GHDL's command line takes no std_logic generic: the vram case's disable_value '0' is set in its netlist here
grep -q "cs_a ? q0 : 16'b1111111111111111" "$out/vram.v" && sed -i "s/cs_a ? q0 : 16'b1111111111111111/cs_a ? q0 : 16'b0000000000000000/" "$out/vram.v" ||
	{ echo "FAIL: the vram netlist's disable value was not found"; grep cs_a "$out/vram.v"; exit 1; }
# the netlists share submodules: keep one copy, and load each .mif as Quartus's ram_init_file would
python3 -I - "$out" <<'PYEOF'
import glob, os, re, sys
out = sys.argv[1]; seen = set(); parts = []
def mif(path, dst):
    depth = 0; words = {}; body = False
    for l in open(path):
        l = l.split('--')[0].strip().rstrip(';').strip()
        u = l.upper()
        if not body:
            if u.startswith('DEPTH'): depth = int(u.split('=')[1])
            elif u.startswith('DATA_RADIX') and 'HEX' not in u: sys.exit('FAIL: %s is not HEX' % path)
            if 'BEGIN' in u: body = True
            continue
        if u == 'END': break
        if ':' in l:
            a, v = l.split(':'); words[int(a, 16)] = int(v, 16)
    open(dst, 'w').write(''.join('%x\n' % words[k] for k in range(depth)))
n = 0
for fn in sorted(glob.glob(out + '/*.v')):
    for m in re.finditer(r'^module (\S+)\n.*?^endmodule\n', open(fn).read(), re.S | re.M):
        if m.group(1) in seen: continue
        seen.add(m.group(1)); mod = m.group(0)
        for i in list(re.finditer(r'\(\* ram_init_file="([^"]+)" \*\) reg \[[^\]]+\] (\w+)\[(\d+):0\] ;', mod)):
            h = os.path.join(out, re.sub(r'\W', '_', i.group(1)) + '.hex'); mif(i.group(1), h); n += 1
            mod = mod.replace(i.group(0), i.group(0) + '\n  initial $readmemh("%s", %s);' % (h, i.group(2)))
        parts.append(mod)
if n < 4: sys.exit('FAIL: %d init files found in the netlists, 4 expected' % n)
open(out + '/duts.v', 'w').write('\n'.join(parts))
PYEOF
mkdir -p "$out/w/rtl/HUC6280"; cp rtl/huc6260_palette_init.mif "$out/w/rtl/"; cp rtl/HUC6280/voltab.mif "$out/w/rtl/HUC6280/"
iverilog -g2012 -DTGFX_A5_RDW_X -o "$out/tb.vvp" -s tgfx_ram_tb tb/de25/tgfx_ram_tb.sv de25/rtl/tgfx_ram_a5.sv "$out/duts.v" "$mf" 2>&1 |
	grep -v 'coerced to inout\|sorry: constant selects\|timescale\|ignored attribute' || true
(cd "$out/w" && vvp -n ../tb.vvp +n="${2:-100000}") | grep -v '^VCD\|finish called\|readmemh' | tee "$out/log"
[ "$(grep -c '^PASS' "$out/log")" = 9 ] && echo "tgfx_ram: PASS" || { echo "tgfx_ram: FAIL"; exit 1; }
