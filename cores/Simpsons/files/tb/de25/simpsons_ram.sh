#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAM texts of the DE25 build against the DE10 build's (simpsons_ram_tb.v), and the credits ROM's two forms.
# usage: simpsons_ram.sh <scratch folder>   needs iverilog, python3
set -eu
out=$1; mkdir -p "$out"
cd "$(dirname "$0")/../.."
R=rtl/vendor/jtcores/modules/jtframe/hdl/ram N=de25/rtl/jtframe_de25_dual_ram.v
sed -n '/^\/\/ Simple dual-port RAM module/,$p' rtl/features/hiscore_upstream.v > "$out/hs.v"
SRC="$R/jtframe_dual_ram.v $R/jtframe_ram.v $R/jtframe_rpwp_ram.v $out/hs.v"
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$out/gold.v" $SRC
sed -i 's/\bjtframe_dual_ram\(_cen\)\?\b/gold_ram\1/g; s/\bjtframe_ram\b/gold_sram/g; s/\bjtframe_rpwp_ram\b/gold_rpwp/g; s/\bdpram_hs\b/gold_hs/g' "$out/gold.v"
bad=0
want() {   # <PASS|FAIL> <what> <array file>
	# shellcheck disable=SC2086
	iverilog -g2012 -s test -DMISTER_DE25 -DJTFRAME_DE25_RAMX -DJTFRAME_DE25_CLKCHECK -o "$out/r.vvp" tb/de25/simpsons_ram_tb.v "$out/gold.v" $SRC "$3"
	r=$(vvp -n "$out/r.vvp") || true
	printf '%s\n' "$r" | grep '^compared' | sed 's/^/       /'
	v=$(printf '%s\n' "$r" | grep -x 'PASS\|FAIL' || echo 'did not run')
	if [ "$v" = "$1" ]; then echo "ok   $2: $v"; else echo "BAD  $2: $v, expected $1"; printf '%s\n' "$r" | head; bad=1; fi
}
want PASS "each RAM text" $N
sed 's/sel1 <= we1 || pw0 \&\& pa0==addr1 || /sel1 <= we1 || /' $N > "$out/f1.v"
sed "s/wire          land0 = .*/wire          land0 = 1'b0;/" $N > "$out/f2.v"
for f in f1 f2; do cmp -s "$out/$f.v" $N && { echo "BAD  $f changed nothing"; bad=1; }; done
want FAIL "fault: no old word beside a late write" "$out/f1.v"
want FAIL "fault: port 0's writes are lost" "$out/f2.v"
python3 -I - <<'PYEOF' || bad=1
import re, sys
mif = open('credits/generated/meatcore_credits.mif').read()
rdx = {'HEX': 16, 'UNS': 10, 'DEC': 10, 'BIN': 2}
ar, dr = (rdx[re.search(k + r'_RADIX\s*=\s*(\w+)', mif)[1]] for k in ('ADDRESS', 'DATA'))
m = {}
for a, b, d in re.findall(r'^\s*\[?(\w+)(?:\.\.(\w+)\])?\s*:\s*(\w+)\s*;', mif.split('BEGIN')[1], re.M):
    for k in range(int(a, ar), int(b or a, ar) + 1): m[k] = int(d, dr)
v = {int(a): int(d) for a, d in re.findall(r"mem\[(\d+)\] = \d+'d(\d+);", open('credits/generated/credits_rom.sv').read())}
print('%s   credits ROM: the MIF of the DE10 build and the array of this one, %d words' % ('ok' if m == v and len(v) == 2048 else 'BAD', len(v)))
sys.exit(m != v)
PYEOF
rm -f "$out"/r.vvp
[ $bad = 0 ] && echo "simpsons_ram: PASS" || { echo "simpsons_ram: FAIL"; exit 1; }
