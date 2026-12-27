#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro and every Verilog file of Odyssey2_DE25.qsf (de25/tools/qfiles.py),
# stand-ins for the HPS and the IP, and sys/ascal.vhd as GHDL's netlist. Verilator reads it all with -Wall; an error, an
# implicit net, a multiply driven or undriven net, a missing pin, a truncated width, a latch or a combinational loop in
# the core fails, except those in tb/de25/o2_elab.allow (FILE|WARNING|TEXT|reason). slang elaborates the same files and
# finds names used before their declaration. Then planted faults, each of which must be seen. Nothing is simulated.
# Needs verilator 5, slang and GHDL 4. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/o2_elab; mkdir -p "$O"
for t in verilator slang ghdl; do command -v $t >/dev/null || { echo "o2_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
grep -q '^module ascal$' "$O/ascal.v" || { echo "FAIL o2_elab: no module ascal in GHDL's netlist"; exit 1; }
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
# the framework's one-output de25_pll_core becomes this core's, with the other three PLLs and the selector
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
for m, p in (('de25_pll_core', ', input wire permit_cal'), ('de25_pll_vid', ''), ('de25_pll_vid_alt', ''), ('de25_pll_vid_alt2', '')):
    t += '\nmodule %s(input wire refclk, input wire rst%s, output wire outclk_0, output wire locked);\n' % (m, p)
    t += 'assign outclk_0 = refclk;\nassign locked = ~rst%s;\nendmodule\n' % (' & permit_cal' if p else '')
t += '''
module de25_clkmux4(input wire inclk0x, input wire inclk1x, input wire inclk2x, input wire inclk3x, input wire [1:0] clkselect,
	input wire ena, output wire outclk);
wire [3:0] c = {inclk3x, inclk2x, inclk1x, inclk0x};
assign outclk = c[clkselect] & ena;
endmodule
'''
open(O + '/stubs.sv', 'w').write(t)
e = qfiles.parse('Odyssey2_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL o2_elab: missing %s' % missing)
defs = [x.value for x in e if x.kind == 'VERILOG_MACRO']
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
bench = [O + '/stubs.sv', O + '/ascal.v', 'tb/de25/hps_subsys_bfm.sv']
# verilator 5.053 loses this localparam in one of the module's copies and calls it "not const"; slang reads the file as it
# is. Verilator gets a copy with the constant's value; a wrong value would be a width error at u_ss.
src = 'rtl/board/parts/ttl_74ls74.sv'
t = open(src).read()
assert t.count('localparam int SS_BITS = $bits(state_t);') == 1 and hdl.count(src) == 1
open(O + '/ttl_74ls74.sv', 'w').write(t.replace('$bits(state_t);', '2;'))
open(O + '/files.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + hdl) + '\n')
print('o2_elab: %d macros, %d files' % (len(defs), len(hdl)))
PYEOF
cat > "$O/check.py" <<'PYEOF'
# usage: check.py VERILATOR_LOG SLANG_LOG [WARNING TEXT]: the two logs judged; with WARNING and TEXT, that failure must be there
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'WIDTHTRUNC')
is_core = lambda f: f.startswith(('rtl/', 'de25/rtl/')) or f == 'Odyssey2.sv'
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/o2_elab.allow') if l.strip() and not l.startswith('#')]
vlog, slog = (open(x, errors='replace').read().split('\n') for x in sys.argv[1:3])
want = sys.argv[3:]
fails, n = [], 0
if not any(l.startswith('%Warning') for l in vlog): fails.append(('Error', 'verilator said nothing'))
if not any(re.match(r'Build (succeeded|failed): ', l) for l in slog): fails.append(('Error', 'slang did not finish'))
for i, l in enumerate(vlog):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    kind, tag, f, ln, text = m.groups()
    core = bool(f) and is_core(f)
    if kind == 'Error' and 'Exiting due to' in text: continue
    # an open output is harmless: only open inputs count, with the port's direction from the lines below the message
    inp = tag == 'PINMISSING' and not re.search(r'\boutput\b', ' '.join(vlog[i+1:i+6]).split('Location of port declaration')[-1].split('%')[0])
    # a net narrower than the port that drives it is a WIDTHEXPAND
    port = tag == 'WIDTHEXPAND' and 'port connection' in text
    if kind == 'Error' or tag == 'IMPLICIT' or (core and (tag in bad or inp or port)):
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit: hit[0][-1] += 1; n += 1; continue
        fails.append((tag or kind, '%s:%s: %s' % (f, ln, text[:200])))
fw = 0
for l in slog:
    m = re.match(r'(\S+?):(\d+):\d+: error: (.*)', l)
    if not m: continue
    # EARLY in the allow list: one name of one framework file, used before its declaration. A core file has none
    e = re.match(r"identifier '(\w+)' used before its declaration$", m.group(3))
    hit = [a for a in allow if e and m.group(1).startswith('sys/') and a[:3] == [m.group(1), 'EARLY', e.group(1)]]
    if hit: hit[0][-1] += 1; fw += 1; continue
    fails.append(('slang', '%s:%s: %s' % m.groups()))
for a in allow:
    if not a[-1]: fails.append(('stale', 'entry in o2_elab.allow: ' + '|'.join(a[:3])))
if want: sys.exit(0 if any(t == want[0] and want[1] in x for t, x in fails) else 1)
for t, x in fails: print('FAIL %s %s' % (t, x))
print('o2_elab: %d allowed, %d early names in sys/, %d failures' % (n, fw, len(fails)))
sys.exit(1 if fails else 0)
PYEOF
# elab TAG FILES: both tools on the list of files; the logs name the DE10's file, not the copy
elab() {
	sed "s#^rtl/board/parts/ttl_74ls74.sv\$#$O/ttl_74ls74.sv#" "$2" > "$O/$1.v.f"
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys/de25 -Isys \
		-Irtl/savestate -Irtl/cart --top-module de25_top -f "$O/$1.v.f" > "$O/$1.v.log" 2>&1 || true
	slang --error-limit 0 --timescale 1ns/1ps -I . -I "$O" -I sys/de25 -I sys -I rtl/savestate -I rtl/cart --top de25_top \
		$(cat "$2") > "$O/$1.s.log" 2>&1 || true
	sed -i "s#$O/ttl_74ls74.sv#rtl/board/parts/ttl_74ls74.sv#" "$O/$1.v.log"
}
f=0
elab lint "$O/files.f"
echo "o2_elab: verilator $(grep -c '^%Warning' "$O/lint.v.log" || true) warnings, $(grep -c '^%Error' "$O/lint.v.log" || true) errors; slang: $(tail -1 "$O/lint.s.log")"
python3 -I "$O/check.py" "$O/lint.v.log" "$O/lint.s.log" || f=1
# plant NAME FILE SED WARNING TEXT: the change in a copy of FILE must bring that failure
plant() {
	sed "$3" "$2" > "$O/planted.sv"
	if cmp -s "$O/planted.sv" "$2"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	sed "s#^$2\$#$O/planted.sv#" "$O/files.f" > "$O/planted.f"
	elab planted "$O/planted.f"
	sed -i "s#$O/planted.sv#$2#" "$O/planted.v.log" "$O/planted.s.log"
	if python3 -I "$O/check.py" "$O/planted.v.log" "$O/planted.s.log" "$4" "$5"; then echo "ok   fault seen: $1"
	else echo "FAIL fault '$1' not seen"; f=1; fi
}
B=rtl/board/board_g7000.sv
plant "a net without a driver" $B '/assign ms     = ic11_qn\[1\];/d' UNDRIVEN "'ms'"
plant "a net with two drivers" $B 's/assign ms     = ic11_qn\[1\];/& assign ms = ic11_qn[2];/' slang "'ms'"
plant "a net that is not declared" $B 's/\.q_n_o   (ic11_qn),/.q_n_o   (ic11_qz),/' IMPLICIT "'ic11_qz'"
plant "a name used before its declaration" $B 's/logic \[2:1\] ic11_qn;/wire early = lately; wire lately = clk;/' slang "'lately' used before"
plant "a combinational loop" $B 's/assign vint_n = ic11_qn\[2\];/wire lpx = vint_n ^ ms; assign vint_n = lpx \& ic11_qn[2];/' UNOPTFLAT "u_g7000.vint_n'"
plant "a truncated width" $B 's/assign ms     = ic11_qn\[1\];/assign ms = ic11_qn;/' WIDTHTRUNC "ic11_qn"
plant "a net narrower than its port" $B 's/logic \[2:1\] ic11_qn;/logic [1:1] ic11_qn;/' WIDTHEXPAND "port connection"
plant "a pin left out" $B 's/^\t\t\.d_i     ({ms,       1.b1}),$//' PINMISSING "'d_i'"
[ $f = 0 ] && echo "PASSED: o2_elab" || { echo "FAILED: o2_elab"; exit 1; }
