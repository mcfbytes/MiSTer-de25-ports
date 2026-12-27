#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro of VirtualBoy_DE25.qsf, every core file of de25/files_de25.qip, the
# framework's bench stubs for the IP, and sys/ascal.vhd as GHDL's netlist. Verilator reads it all with -Wall; an error,
# an implicit net, a multiply driven, undriven or truncated net, a latch or a combinational loop in the core fails, except
# those in tb/de25/vb_elab.allow (each with its reason). Then slang (yosys) reads emu by the letter of IEEE 1800, and a
# name used before its declaration fails; yosys check then names every bit of emu without a driver or with two. At the end
# planted faults must fail. Elaboration only: nothing is simulated.
# Needs verilator 5, GHDL 4 and yosys with slang. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "vb_elab.sh: needs $t" >&2; exit 2; }; done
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
# the stubs' one-output de25_pll_core becomes this core's
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t += '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}};
assign locked = ~rst;
endmodule
'''
open(O + '/vb_stubs.sv', 'w').write(t)
qsf = open('VirtualBoy_DE25.qsf').read()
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
bench = [O + '/vb_stubs.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/vb_elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
open(O + '/vb_slang.f', 'w').write(' '.join(['-D' + d for d in defs] + [O + '/vb_stubs.sv'] + fw + core))
print('vb_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
cat > "$O/judge.py" <<'PYEOF'
import re, sys
# judge.py NAME TOP: reads NAME.lint, NAME.slang and NAME.check; TOP is the path NAME used for VirtualBoy.sv
name, top = sys.argv[1:3]
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'WIDTHTRUNC',
       'SELRANGE', 'CASEINCOMPLETE', 'PROCASSWIRE', 'ASSIGNIN', 'MODDUP')
def log(kind): return open(name + '.' + kind, errors='replace').read().replace(top, 'VirtualBoy.sv')
allow = []
for l in open('tb/de25/vb_elab.allow'):
    if l.strip() and not l.startswith('#'):
        allow.append(l.rstrip('\n').split('|') + [0])
n = fail = 0
def judge(f, tag, text, line, quoted=False):
    global n, fail
    hit = [a for a in allow if a[0] == f and a[1] == tag and (("'%s'" % a[2]) if quoted else a[2]) in text]
    if hit: hit[0][-1] += 1; n += 1
    else: fail += 1; print('FAIL ' + line[:230])
# verilator: the direction of an open pin is not in its message, so the outputs of hps_io come from its text
outputs = set(re.findall(r'^\s*output\s+(?:reg|wire|logic)?\s*(?:\[[^]]*\]\s*)?(\w+)', open('sys/hps_io.sv').read(), re.M))
seen = 0
for l in log('lint').splitlines():
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    seen += 1
    kind, tag, f, ln, text = m.groups()
    core = f and (f.startswith('rtl/') or f.startswith('de25/rtl') or f == 'VirtualBoy.sv')
    if kind == 'Error' and 'Exiting due to' in text: continue
    line = '%s %s:%s: %s' % (tag or kind, f, ln, text)
    if core and tag == 'PINMISSING':
        if f == 'VirtualBoy.sv' and re.search(r"'(\w+)'", text).group(1) in outputs: continue
        judge(f, tag, text, line, True)
    # a net narrower than the output port that drives it is WIDTHEXPAND to verilator
    elif kind == 'Error' or tag == 'IMPLICIT' or (core and (tag in bad or (tag == 'WIDTHEXPAND' and 'utput port' in text))):
        judge(f, tag, text, line)
if not seen: fail += 1; print('FAIL verilator said nothing')
# slang: every error counts, the framework's known ones are in the allow file by name
s = log('slang')
if not re.search(r'^Build (succeeded|failed)', s, re.M): fail += 1; print('FAIL slang did not finish: ' + s[-200:])
for m in filter(None, (re.match(r'(?:\./)?(\S+?):(\d+)(?::\d+)?: error: (.*)', x, re.I) for x in s.splitlines())):
    judge(m.group(1), 'SLANG', m.group(3), 'slang %s:%s: %s' % m.groups(), True)
# yosys check on emu's netlist: a used bit with no driver or with two, a loop
s = log('check')
v = re.findall(r'Found and reported (\d+) problems', s)
if not v: fail += 1; print('FAIL yosys check did not finish: ' + (re.findall(r'^.*ERROR.*$', s, re.M) or [s[-200:]])[0])
for x in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', s, re.M): judge('emu', 'CHECK', x, 'check ' + x)
for a in allow:
    if not a[-1]: fail += 1; print('FAIL stale entry in vb_elab.allow: ' + '|'.join(a[:3]))
print('%s: vb_elab, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', n, fail))
sys.exit(1 if fail else 0)
PYEOF
INC="-I. -I$O -Isys/de25 -Isys -Irtl/NECv810"
slang() {   # LOG FILE-LIST
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $INC $(cat "$2")" > "$1" 2>&1 || true
}
elab() {   # NAME TOP
	sed "s|^VirtualBoy\.sv$|$2|" "$O/vb_elab.f" > "$O/$1.f"
	sed "s#\(^\| \)VirtualBoy\.sv\( \|\$\)#\1$2\2#" "$O/vb_slang.f" > "$O/$1.sf"
	grep -q "$2" "$O/$1.f" && grep -q "$2" "$O/$1.sf" || { echo "FAIL $2 is not in a file list"; return 1; }
	# shellcheck disable=SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY $INC \
		--top-module de25_top -f "$O/$1.f" > "$O/$1.lint" 2>&1 || true
	slang "$O/$1.slang" "$O/$1.sf"
	# the framework's video_freak is a black box here: this front end refuses its mixed assignments; verilator reads it above
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak --keep-hierarchy --error-limit 0 \
		--top emu $INC $(cat "$O/$1.sf"); proc; check" > "$O/$1.check" 2>&1 || true
	python3 -I "$O/judge.py" "$O/$1" "$2"
}
fail=0
elab base VirtualBoy.sv || fail=1
# the control: with upstream's order of declarations in NECv810.sv, slang must complain about that file
sed 's/^\(`ifn*def\) MISTER_DE25$/\1 VB_NEVER/' rtl/NECv810/NECv810.sv > "$O/nec_upstream.sv"
sed "s|rtl/NECv810/NECv810\.sv|$O/nec_upstream.sv|" "$O/vb_slang.f" > "$O/ctl.sf"
slang "$O/ctl.slang" "$O/ctl.sf"
c=$(grep -c 'nec_upstream.*before its declaration' "$O/ctl.slang" || true)
[ "$c" -gt 0 ] && echo "ok   control: $c early uses with upstream's order in NECv810.sv" || { echo "FAIL the control: slang misses upstream's order in NECv810.sv"; fail=1; }
fault() {   # NAME WHAT MESSAGE SED
	sed -e "$4" VirtualBoy.sv > "$O/f_$1.sv"
	cmp -s VirtualBoy.sv "$O/f_$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	elab "f_$1" "$O/f_$1.sv" > "$O/f_$1.out" || true
	if grep -q "^FAIL $3" "$O/f_$1.out"; then printf '%s\n' "ok   fault $1 ($2) fails: $(grep -m1 "^FAIL $3" "$O/f_$1.out" | cut -c6-130)"
	else echo "FAIL fault $1 ($2) was not seen"; head -3 "$O/f_$1.out"; fail=1; fi
}
fault nodrv "a net's only assign removed"        "check Wire.*cpu_shadow_pop_w"  's/^\tassign cpu_shadow_pop_w = .*//'
fault twodrv "a net with two assigns"            "check multiple.*cpu_shadow_pop_w" 's/^\tassign cpu_shadow_pop_w = .*/&\n\tassign cpu_shadow_pop_w = cpu_shadow_full_w;/'
fault trunc "a word cut by one bit"              "WIDTHTRUNC"                    's/wire \[40:0\] cpu_shadow_head_w/wire [39:0] cpu_shadow_head_w/'
fault narrow "a net narrower than its output port" "WIDTHEXPAND.*utput port"     's/wire  *\[15:0\]  *ioctl_dout;/wire [14:0] ioctl_dout;/'
fault implicit "a net that is not declared"      "\(IMPLICIT\|slang\|Error\)"      's/^\(\t*wire \)*\(.*\)clk_ram_pin;/\1clk_ram_pin_x;/'
[ $fail = 0 ] && echo "PASSED: vb_elab" || { echo "FAILED: vb_elab"; exit 1; }
