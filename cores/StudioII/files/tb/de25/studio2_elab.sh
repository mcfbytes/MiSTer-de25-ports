#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro of Studio-II_DE25.qsf, every core file of de25/files_de25.qip, the
# framework's bench stubs for the IP, and sys/ascal.vhd as GHDL's netlist. Verilator lints it all: an error, an implicit
# net, or an undriven, multiply driven or cut net, an open input, a latch or a loop in the core fails, except those in
# tb/de25/studio2_elab.allow (each with its reason). slang and yosys then read emu for late-declared nets and
# conflicting drivers, which Verilator does not report, and planted faults must be seen. Nothing is simulated.
# Needs verilator 5, GHDL 4 and yosys with slang on PATH. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/studio2_elab; rm -rf "$O"; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "studio2_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" ||
	{ cat "$O/ascal.err"; echo "FAILED: studio2_elab, ascal"; exit 1; }
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
# ascal's netlist has no parameters: a wrapper takes the instance's
s = open(O + '/ascal_nl.v').read()
s = re.sub(r'^module ascal\b', 'module ascal_nl', s, flags=re.M)
# GHDL's netlist is Verilog-2005, where a SystemVerilog word may be a name
open(O + '/ascal_nl2.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % p for p in ports), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports), 'endmodule']
open(O + '/ascal_wrap.sv', 'w').write('\n'.join(w) + '\n')
# the stubs' one-output de25_pll_core becomes this core's, with two
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t += '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign {outclk_0, outclk_1} = {2{refclk}};
assign locked = ~rst;
endmodule
'''
open(O + '/studio2_stubs.sv', 'w').write(t)
qsf = open('Studio-II_DE25.qsf').read()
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
# the include directories the project names
inc = ['-I' + re.sub(r'^de25/\.\./', '', 'de25/' + d) for q in ('de25/de25.qip', 'de25/files_de25.qip')
       for d in re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \S+ (\S+) \]', open(q).read(), re.M)]
assert 'Studio-II.sv' in core and 'de25/de25_top.sv' in fw and '-Irtl' in inc, 'file lists not read'
bench = [O + '/studio2_stubs.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + inc + bench + fw + core) + '\n')
print('studio2_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
# lint NAME STUDIO-II.SV RCASTUDIOII.SV CDP1802.V: the findings go to $O/NAME.vbad; true if there are none
lint() {
	v=0
	sed -e "s#^Studio-II\.sv\$#$2#" -e "s#^rtl/rcastudioii\.sv\$#$3#" -e "s#^rtl/cdp1802\.v\$#$4#" "$O/elab.f" > "$O/$1.f"
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys \
		--top-module de25_top -f "$O/$1.f" > "$O/$1.log" 2>&1 || v=$?
	echo "studio2_elab $1: verilator exit $v, $(grep -c '^%Warning' "$O/$1.log" || true) warnings, $(grep -c '^%Error' "$O/$1.log" || true) errors"
	python3 -I - "$O/$1.log" "$v" > "$O/$1.vbad" <<'PYEOF'
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE',
       'USEBEFOREDECL', 'PINMISSING', 'SELRANGE', 'WIDTHTRUNC', 'CASEINCOMPLETE', 'CASEOVERLAP')
def output_pin(i):
    # an instance's open pin: the message goes on with the port's own line; an open output harms nothing
    for l in lines[i + 1:i + 8]:
        if l[0] == '%': break
        if re.match(r'\s*\d+ \|\s*output\b', l): return True
    return False
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/studio2_elab.allow') if l.strip() and not l.startswith('#')]
allow = [a for a in allow if a[1] not in ('slang', 'yosys')]
fail = seen = 0
lines = open(sys.argv[1], errors='replace').read().splitlines()
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    seen += 1
    kind, tag, f, ln, text = m.groups()
    # the bench's own files in $O are not the core's; a planted copy, named as its fault, is
    core = f and (f.startswith(('rtl/', 'de25/rtl')) or f in ('Studio-II.sv', sys.argv[1][:-4] + '.sv'))
    if kind == 'Error' and 'Exiting due to' in text: continue
    if tag == 'PINMISSING' and output_pin(i): continue
    # a net narrower than the output port that drives it is reported as an expansion, and is cut
    cut = tag == 'WIDTHEXPAND' and text.startswith('Output port connection')
    if kind == 'Error' or tag == 'IMPLICIT' or (core and (tag in bad or cut)):
        hit = [a for a in allow if a[0] == f and a[1] == tag and re.search(re.escape(a[2]) + r'(?!\w)', text)]
        if hit: hit[0][-1] += 1; continue
        fail += 1; print('verilator %s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
if sys.argv[2] != '0' and not fail: print('verilator exit %s with no error read' % sys.argv[2])
if not seen: print('no verilator message at all: was the design read?')
for a in allow:
    if not a[-1]: print('stale entry in studio2_elab.allow: ' + '|'.join(a[:3]))
PYEOF
	[ ! -s "$O/$1.vbad" ]
}
rc=0
if lint base Studio-II.sv rtl/rcastudioii.sv rtl/cdp1802.v; then echo "verilator: no finding outside studio2_elab.allow"
else rc=1; sed 's/^/FAIL /' "$O/base.vbad" | head -60; fi
# slang and yosys read emu: Verilator reports neither a net used above its declaration nor one that two assigns drive.
# yosys refuses video_freak's mix of = and <= on hinteger: changed in a copy, for this check only, and
# so is ramstyle = "logic", which yosys takes as an order to infer a memory
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
cmp -s sys/video_freak.sv "$O/video_freak_y.sv" && { echo "FAILED: studio2_elab, video_freak.sv has changed"; exit 1; }
unstyle() { sed 's/(\* ramstyle = "logic" \*)//' "$1" > "$2"; ! cmp -s "$1" "$2" || { echo "FAILED: studio2_elab, $1 has changed"; exit 1; }; }
D=$(grep '^-[DI]' "$O/elab.f" | tr '\n' ' ')
F=$(grep -vE '^-[DI]|_nl2\.v$|/ascal_wrap\.sv$|hps_subsys_bfm|^Studio-II\.sv$|^rtl/rcastudioii\.sv$|^rtl/cdp1802\.v$' "$O/elab.f" | tr '\n' ' ')
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $D -I. -I$O -Isys"
emu() { # NAME STUDIO-II.SV RCASTUDIOII.SV CDP1802.V: the findings go to $O/NAME.bad; true if there are none
	yosys -m slang -p "read_slang --ast-compilation-only $SL $F $4 $3 $2" > "$O/$1.slang.log" 2>&1 || :
	Y=$(echo "$F" | sed "s#sys/video_freak\.sv#$O/video_freak_y.sv#")
	unstyle "$3" "$O/$1.rca_y.sv"; sed 's/(\* ramstyle = "logic" \*)//' "$4" > "$O/$1.cdp_y.v"
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL $Y $O/$1.cdp_y.v $O/$1.rca_y.sv $2; hierarchy; proc; check; opt_clean; tee -o $O/$1.latch select -list t:\$dlatch t:\$adlatch t:\$_DLATCH*" \
		> "$O/$1.yosys.log" 2>&1 || :
	python3 -I - "$O/$1.slang.log" "$O/$1.yosys.log" "$O/$1.latch" > "$O/$1.bad" <<'PYEOF'
import re, sys
sl, ys = (open(f, errors='replace').read() for f in sys.argv[1:3])
allow = {}
for l in open('tb/de25/studio2_elab.allow'):
    a = l.rstrip('\n').split('|')
    if len(a) == 4 and a[1] in ('slang', 'yosys'): allow[a[0] if a[1] == 'slang' else 'yosys', a[2]] = 0
if not re.search(r'^Build (succeeded|failed)', sl, re.M): print('slang did not run: ' + sl[-200:])
for l in sl.splitlines():
    if ' ERROR: ' not in l: continue
    m = re.match(r"(\S+?):.*identifier '(\w+)' used before its declaration", l)
    if m and m.groups() in allow: allow[m.groups()] += 1
    else: print('slang ' + l)
if not re.search(r'^Found and reported \d+ problems', ys, re.M): print('yosys did not reach its check: ' + ys[-300:])
for l in ys.splitlines():
    if ' ERROR: ' in l or re.search(r'conflicting drivers|used but has no driver|logic loop', l):
        m = re.search(r'conflicting drivers for (\w+)\$\S+\.\\(\w+) ', l)
        k = ('yosys', '%s.%s' % m.groups()) if m else None
        if k in allow: allow[k] += 1
        else: print('yosys ' + l)
for l in open(sys.argv[3]): print('yosys latch ' + l.strip())
for a in allow:
    if not allow[a]: print('stale entry in studio2_elab.allow: %s %s' % a)
PYEOF
	[ ! -s "$O/$1.bad" ]
}
if emu emu Studio-II.sv rtl/rcastudioii.sv rtl/cdp1802.v; then echo "slang and yosys: no late, undriven or conflicting net and no latch in emu"
else rc=1; sed 's/^/FAIL /' "$O/emu.bad" | cut -c1-260 | head -40; fi
plant() { # NAME emu|lint FILE WHAT_MUST_BE_REPORTED PYTHON_EDIT_OF_s
	python3 -I -c "
s = o = open('$3').read()
$5
assert s != o
open('$O/$1.sv', 'w').write(s)" || { echo "FAIL fault $1 did not apply"; rc=1; return; }
	a=Studio-II.sv; b=rtl/rcastudioii.sv; c=rtl/cdp1802.v
	case $3 in "$a") a=$O/$1.sv;; "$b") b=$O/$1.sv;; "$c") c=$O/$1.sv;; esac
	"$2" "$1" "$a" "$b" "$c" || :
	if [ "$2" = lint ]; then r=$O/$1.vbad; else r=$O/$1.bad; fi
	if grep -q "$4" "$r"; then echo "ok   fault caught: $1"; else echo "FAIL fault $1 not caught"; rc=1; fi
}
plant sdram_pin_driven_twice emu Studio-II.sv 'conflicting drivers.*SDRAM_nWE' "s = s.replace('assign VGA_SL = 0;', 'assign VGA_SL = 0; assign SDRAM_nWE = clk_sys;')"
plant osk_a_undriven emu Studio-II.sv 'osk_a.*no driver' "s = s.replace('assign osk_a = ', 'wire [9:0] osk_x = ')"
plant ram_q_late emu rtl/rcastudioii.sv "'ram_q' used before" "s = s.replace('wire  [7:0] ram_d, ram_q;', 'wire  [7:0] ram_d;').replace('assign ram_q = fn_active', 'wire [7:0] ram_q = fn_active')"
plant sc_latch emu rtl/cdp1802.v 'yosys latch' "s = s.replace(\"default:          SC = 2'b01;\", '')"
plant ram_a_cut lint rtl/rcastudioii.sv 'WIDTHEXPAND.*ram_a' "s = s.replace('wire [15:0] ram_a;', 'wire [14:0] ram_a;', 1)"
plant sc_open lint rtl/rcastudioii.sv 'UNDRIVEN\|PINMISSING' "s = s.replace('assign      cart_dl = ', 'wire cart_x = ')"
[ $rc = 0 ] && echo "PASSED: studio2_elab" || { echo "FAILED: studio2_elab"; exit 1; }
