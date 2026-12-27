#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's microcode matrices (rtl/VM1/vm1_plm.v, casex with x bits) beside vm1_plm_a5.v and beside the ==? form that
# bk_machine.sh gives its upstream side, in a four-state simulator: opcodes and states made from every term
# (its x bits at random, then with each other bit turned over), random ones, and a planted fault.
# usage: tb/de25/bk_plm.sh [N]   (default 500 random inputs, besides those made from the terms)   env: DE25_TB_OUT; iverilog on PATH, or DE25_TB_IMAGE (docker)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-500}; mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/bk_plm.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
python3 -I - "$out" "$N" <<'PY'
import random, re, sys
O, N = sys.argv[1:]
up = open('rtl/VM1/vm1_plm.v', encoding='latin-1').read(); a5 = open('de25/rtl/vm1_plm_a5.v', encoding='latin-1').read()
mods = re.findall(r'^module (\w+)\s*(?:#\([^)]*\)\s*)?\((.*?)\);', re.sub(r'//[^\n]*', '', up), re.M | re.S)
def ren(s, x): return re.sub(r'(?m)^module (\w+)', r'module \1' + x, s)
eq, n = re.subn(r"cmp\(\{ir, mr\}, \{16'b([01x]{16}), 15'b([01x]{15})\}\)", r"({ir, mr} ==? 31'b\1\2)", up); assert n == 497
open(O + '/all.sv', 'w').write(ren(up, '_u') + ren(a5, '_a') + ren(eq, '_e'))
at = [m.end() for m in re.finditer(r"cmp\(\{ir, mr\}, 31'b", a5)]
for f, k in (('bad1', 40), ('bad2', 130), ('bad3', 300)):      # a care bit dropped in one term
    i = at[k]; bad = a5[:i] + a5[i:i + 31].replace('1', '0', 1) + a5[i + 31:]
    open('%s/%s.sv' % (O, f), 'w').write(ren(up, '_u') + ren(bad, '_a') + ren(eq, '_e'))
rnd = random.Random(7); inp = []
for a, b in re.findall(r"cmp\(\{ir, mr\}, \{16'b([01x]{16}), 15'b([01x]{15})\}\)", up):
    v = int(''.join(rnd.choice('01') if c == 'x' else c for c in a + b), 2); inp += [v] + [v ^ 1 << (30 - k) for k, c in enumerate(a + b) if c != 'x']
inp += [rnd.getrandbits(31) for _ in range(int(N))]
open(O + '/in.hex', 'w').write(''.join('%08x\n' % v for v in inp)); N = len(inp)
t = ['module tb; reg [31:0] in [0:%d]; initial $readmemh("%s/in.hex", in);' % (N - 1, O), ' integer n, bad = 0, one = 0; reg [15:0] ir; reg [14:0] mr;']; cmp = []
for k, (m, ports) in enumerate(mods):
    ps = [(d, r or '', p) for d, r, p in re.findall(r'(input|output)\s*(?:wire|reg)?\s*(\[[^]]+\])?\s*(\w+)', ports)]
    ins, outs = [p for p in ps if p[0] == 'input'], [p for p in ps if p[0] == 'output']
    if {p[2] for p in ins} != {'ir', 'mr'}: continue
    for x in 'uae':
        for _, r, p in outs: t.append('wire %s %s%d%s;' % (r, p, k, x))
        t.append('%s_%s i%d%s(%s);' % (m, x, k, x, ', '.join('.%s(%s)' % (p, p) for _, _, p in ins) + ''.join(', .%s(%s%d%s)' % (p, p, k, x) for _, _, p in outs)))
    for _, _, p in outs: cmp.append((p + str(k)))
assert len(cmp) == 2, cmp
c = ' || '.join('%su !== %sa || %su !== %se' % (p, p, p, p) for p in cmp)
t.append('initial begin #1; for (n = 0; n < %s; n = n + 1) begin {ir, mr} = in[n][30:0]; #1;' % N)
t.append(' if (^{%s} === 1\'bx) bad = bad + 1; if (%su !== 34\'d0) one = one + 1;' % (', '.join(p + 'u' for p in cmp), cmp[0]))
t.append(' if (%s) begin bad = bad + 1; if (bad < 3) $display("  differs: ir %%h mr %%h", ir, mr); end end' % c)
t.append(' if (bad == 0) $display("PASS %0d inputs, %0d with a term, both matrices, three forms", n, one); else $display("FAIL %0d differences", bad); $finish; end endmodule')
open(O + '/tb.sv', 'w').write('\n'.join(t) + '\n')
PY
for f in all bad1 bad2 bad3; do run "iverilog -g2012 -s tb -o $out/$f.vvp $out/tb.sv $out/$f.sv && vvp -n $out/$f.vvp" > "$out/$f.log" 2>&1 & done; wait
fail=0
grep '^PASS' "$out/all.log" || { tail -4 "$out/all.log"; fail=1; }
for f in bad1 bad2 bad3; do
	if grep -q '^  differs' "$out/$f.log" && grep -q '^FAIL' "$out/$f.log"; then echo "ok   fault $f:$(grep -m1 '^  differs' "$out/$f.log"), $(grep '^FAIL' "$out/$f.log")"
	else echo "FAIL fault $f: not caught"; tail -3 "$out/$f.log"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: bk_plm.sh, 3 planted faults caught" || { echo "FAILED: bk_plm.sh"; exit 1; }
