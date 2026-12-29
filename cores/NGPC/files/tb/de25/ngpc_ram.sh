#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/ngpc_ram_a5.sv beside upstream's rtl/Mem/cache_ram.v and cache_ram_be.sv (their simulation text) in every
# shape the core instantiates (ngpc_ram_tb.sv), and no instance in the core with a shape missing from the list here.
# With a path to Intel's altera_mf.v also beside the text the DE10 build uses, altsyncram, on that model.
# usage: tb/de25/ngpc_ram.sh [CLOCKS [ALTERA_MF.V]]   (default 200000)   needs iverilog; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-200000} MF=${2:-}
O=$(mktemp -d "${TMPDIR:-/tmp}/ngpc_ram.XXXXXX"); trap 'rm -rf "$O"' EXIT
SHAPES="6,43,0 13,24,0 14,24,0 15,16,0 7,16,1 7,48,1 8,16,1 8,32,1 9,16,1 10,16,1 11,16,1 12,16,1"
python3 -I - "$SHAPES" <<'PYEOF'
import glob, re, sys
want, have = set(sys.argv[1].split()), set()
for f in glob.glob('rtl/**/*.sv', recursive=True):
    t = re.sub(r'//[^\n]*', '', open(f).read())
    if re.search(r'^module cache_ram', t, re.M): continue
    for m in re.finditer(r'\b(cache_ram\w*)\s*#\s*\((.*?)\)\s*\w+\s*\(', t, re.S):
        p = dict(re.findall(r'\.(\w+)\s*\(\s*(\w+)\s*\)', m[2]))
        if m[1] == 'cache_ram' or set(p) != {'ADDR_WIDTH', 'DATA_WIDTH'}: sys.exit('FAIL ngpc_ram: %s: %s' % (f, m[0]))
        have.add('%s,%s,%d' % (p['ADDR_WIDTH'], p['DATA_WIDTH'], m[1].endswith('_be')))
if have != want: sys.exit('FAIL ngpc_ram: shapes in the core and not benched, or stale: %s' % sorted(have ^ want))
print('ngpc_ram: %d shapes, every instance in the core has one of them' % len(have))
PYEOF
iverilog -E -g2012 -o "$O/ref.p" rtl/Mem/cache_ram.v rtl/Mem/cache_ram_be.sv
sed -E 's/^module (cache_ram\w*)/module \1_ref/' "$O/ref.p" > "$O/ref.sv"
REF="$O/ref.sv" X=0
fail=0
one() {   # DUT AW,DW,BE
	a=${2%%,*}; r=${2#*,}
	iverilog -g2012 -Pngpc_ram_tb.AW="$a" -Pngpc_ram_tb.DW="${r%,*}" -Pngpc_ram_tb.BE="${r#*,}" -Pngpc_ram_tb.N="$N" -Pngpc_ram_tb.X="$X" \
		-s ngpc_ram_tb -o "$O/t.vvp" tb/de25/ngpc_ram_tb.sv "$1" $REF > "$O/t.err" 2>&1 && vvp -n "$O/t.vvp" > "$O/t.log" 2>&1
	grep '^PASS\|^FAIL' "$O/t.log" || echo "FAIL ngpc_ram $2: no verdict"
}
for s in $SHAPES; do
	one de25/rtl/ngpc_ram_a5.sv "$s" > "$O/r"; cat "$O/r"; grep -q '^PASS' "$O/r" || fail=1
done
# controls: old data on port A's own write, and byte enables ignored, must be seen
sed 's/q_a <= d_a;/q_a <= mem[addr_a];/' de25/rtl/ngpc_ram_a5.sv > "$O/f1.sv"
sed 's/wren_b_i & be_b_i\[b\]/wren_b_i/' de25/rtl/ngpc_ram_a5.sv > "$O/f2.sv"
for f in f1 f2; do
	cmp -s de25/rtl/ngpc_ram_a5.sv "$O/$f.sv" && { echo "FAIL control $f changes nothing"; fail=1; }
	one "$O/$f.sv" 8,16,1 > "$O/r"; if grep -q '^FAIL.* of ' "$O/r"; then echo "ok   control $f fails"; else echo "FAIL control $f was not seen"; fail=1; fi
done
if [ -n "$MF" ]; then
	iverilog -E -g2012 -DALTERA_RESERVED_QIS -o "$O/mf.p" rtl/Mem/cache_ram.v rtl/Mem/cache_ram_be.sv
	sed -E 's/^module (cache_ram\w*)/module \1_ref/' "$O/mf.p" > "$O/mf.sv"
	grep -q altsyncram "$O/mf.sv" || { echo "FAIL ngpc_ram: no altsyncram in the DE10 text"; fail=1; }
	REF="$O/mf.sv $MF" X=1
	for s in $SHAPES; do
		one de25/rtl/ngpc_ram_a5.sv "$s" > "$O/r"; sed 's/^PASS/&, altsyncram:/' "$O/r"; grep -q '^PASS' "$O/r" || fail=1
	done
	for f in f1 f2; do
		one "$O/$f.sv" 8,16,1 > "$O/r"; if grep -q '^FAIL.* of ' "$O/r"; then echo "ok   control $f fails beside altsyncram"; else echo "FAIL control $f was not seen beside altsyncram"; fail=1; fi
	done
fi
[ $fail = 0 ] && echo "ngpc_ram: PASS" || { echo "ngpc_ram: FAIL"; exit 1; }
