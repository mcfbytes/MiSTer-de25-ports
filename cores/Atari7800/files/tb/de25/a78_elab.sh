#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core (Verilator 5, sys/ascal.vhd through GHDL 4, stubs for the IP); fails on an error, or
# on an undriven, multiply driven or implicit net, latch or loop in the core that a78_elab.allow does not list.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for t in verilator ghdl; do command -v $t >/dev/null || { echo "a78_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
if [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; then
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
		-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err"
	mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
fi
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
# ascal's netlist has no parameters: a wrapper takes the instance's
s = open(O + '/ascal_nl.v').read()
s = re.sub(r'^module ascal\b', 'module ascal_nl', s, flags=re.M)
open(O + '/ascal_nl2.v', 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % p for p in ports), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports), 'endmodule']
open(O + '/ascal_wrap.sv', 'w').write('\n'.join(w) + '\n')
# the stubs' one-output de25_pll_core becomes this core's, with the PAL PLL and the selector
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
for m in ('de25_pll_core', 'de25_pll_vid'):
    t += '''
module %s(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3} = {4{refclk}};
assign locked = ~rst;
endmodule
''' % m
t += '''
module a78_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
'''
open(O + '/a78_stubs.sv', 'w').write(t)
qsf = open('Atari7800_DE25.qsf').read()
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', qsf, re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
def qip(path, base):
    out = []
    for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+(.*)$', open(path).read(), re.M):
        f = re.search(r'qip_path\)\s+"?([^\]" ]+)', m.group(1))
        f = base + '/' + f.group(1) if f else m.group(1).strip().strip('"')
        while re.search(r'[^/.]+/\.\./', f): f = re.sub(r'[^/.]+/\.\./', '', f, count=1)
        out.append(f)
    return out
fw, core = qip('de25/de25.qip', 'de25'), qip('de25/files_de25.qip', 'de25')
fw = [f for f in fw if f not in ('sys/ddr_svc_x',)]
bench = [O + '/a78_stubs.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/a78_elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
print('a78_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys/de25 -Isys \
	--top-module de25_top -f "$O/a78_elab.f" > "$O/a78_elab.log" 2>&1 || rc=$?
echo "a78_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/a78_elab.log" || true) warnings, $(grep -c '^%Error' "$O/a78_elab.log" || true) errors"
python3 -I - "$O/a78_elab.log" <<'PYEOF'
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND')
allow = []
for l in open('tb/de25/a78_elab.allow'):
    if l.strip() and not l.startswith('#'):
        allow.append(l.rstrip('\n').split('|') + [0])
n = fail = 0
for l in open(sys.argv[1], errors='replace'):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    kind, tag, f, ln, text = m.groups()
    core = f and (f.startswith('rtl/') or f.startswith('de25/rtl') or f == 'Atari7800.sv')
    if kind == 'Error' and 'Exiting due to' in text: continue
    if kind == 'Error' or tag == 'IMPLICIT' or (core and tag in bad):
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit: hit[0][-1] += 1; n += 1; continue
        fail += 1; print('FAIL %s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
for a in allow:
    if not a[-1]: fail += 1; print('FAIL stale entry in a78_elab.allow: ' + '|'.join(a[:3]))
print('%s: a78_elab, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', n, fail))
sys.exit(1 if fail else 0)
PYEOF
