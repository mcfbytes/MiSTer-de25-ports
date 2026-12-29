#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro of Gamate_DE25.qsf, every Verilog file of de25/de25.qip and
# de25/files_de25.qip, the framework's bench stubs for the IP, and T65 and sys/ascal.vhd as GHDL's netlists. Verilator
# lints it all: an error, an implicit net, or an undriven, multiply driven, late-declared, cut or wrongly assigned net,
# an open input, a latch or a loop in the core fails, except those in tb/de25/gamate_elab.allow. Nothing is simulated.
# slang and yosys then read emu for late-declared nets and conflicting drivers, and three planted faults must be seen.
# Needs verilator 5, GHDL 4 and yosys with slang on PATH. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gamate_elab; rm -rf "$O"; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "gamate_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
G="--std=08 -frelaxed -fsynopsys -Wno-hide --workdir=$O"
# shellcheck disable=SC2086
ghdl -a $G rtl/t65/T65_Pack.vhd rtl/t65/T65_ALU.vhd rtl/t65/T65_MCode.vhd rtl/t65/T65.vhd
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog T65 > "$O/t65_nl.v" 2> "$O/t65.err" || { cat "$O/t65.err"; echo "FAILED: gamate_elab, T65"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" ||
	{ cat "$O/ascal.err"; echo "FAILED: gamate_elab, ascal"; exit 1; }
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]

def netlist(f, name):
    # renames the module NAME (in any letter case) to NAME_nl and returns its ports: (direction, range, port)
    s = open(f).read()
    s, n = re.subn(r'(?im)^module\s+\\?%s\b' % name, 'module %s_nl' % name, s, count=1)
    assert n == 1, name
    # GHDL's netlist is Verilog-2005, where the SystemVerilog word 'break' is a name
    open(f, 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
    hdr = re.search(r'^module %s_nl\s*\((.*?)\);' % name, s, re.M | re.S).group(1)
    return [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]

p = netlist(O + '/ascal_nl.v', 'ascal')
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % x for x in p), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n) for _, _, n in p), 'endmodule']
# T65 with the port spelling of rtl/gamate_top.sv; the ports it leaves open are left out
p = {n.lower(): (d, r, n) for d, r, n in netlist(O + '/t65_nl.v', 'T65')}
use = re.search(r'^T65 cpu\s*\((.*?)^\);', open('rtl/gamate_top.sv').read(), re.M | re.S).group(1)
use = re.findall(r'^\s*\.(\w+)', use, re.M)
missing = [u for u in use if u.lower() not in p]
assert not missing, missing
w += ['module T65(', ',\n'.join('  %s wire %s %s' % (p[u.lower()][0], p[u.lower()][1], u) for u in use), ');',
      'T65_nl nl(%s);' % ', '.join('.%s(%s)' % (p[u.lower()][2], u) for u in use), 'endmodule']
open(O + '/t65_bb.sv', 'w').write('(* blackbox *)\n' + '\n'.join(w[-5:-2] + w[-1:]) + '\n')
open(O + '/wrap.sv', 'w').write('\n'.join(w) + '\n')
# the stubs' one-output de25_pll_core becomes this core's cascaded one
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', open('tb/de25/de25_stubs.sv').read(), flags=re.M | re.S)
assert n == 1
t += '''
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0,
	output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}};
assign locked = permit_cal & ~rst;
endmodule
// the M20K primitive, only the ports and parameters de25/rtl/ram_a5.sv uses; a name it lacks is an error
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 1, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
endmodule
'''
open(O + '/stubs.sv', 'w').write(t)
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', open('Gamate_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
def qip(path):
    out = []
    for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+) \]', open(path).read(), re.M):
        f = 'de25/' + m.group(1)
        out.append(re.sub(r'^de25/\.\./', '', f))
    return out
fw, core = qip('de25/de25.qip'), qip('de25/files_de25.qip')
assert 'Gamate.sv' in core and 'de25/de25_top.sv' in fw, 'file lists not read'
bench = [O + '/stubs.sv', O + '/wrap.sv', O + '/ascal_nl.v', O + '/t65_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
print('gamate_elab: %d macros, %d framework files, %d files of the core\'s list' % (len(defs), len(fw), len(core)))
PYEOF
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys/de25 -Isys \
	--top-module de25_top -f "$O/elab.f" > "$O/elab.log" 2>&1 || rc=$?
echo "gamate_elab: verilator exit $rc, $(grep -c '^%Warning' "$O/elab.log" || true) warnings, $(grep -c '^%Error' "$O/elab.log" || true) errors"
v=$rc; rc=0
python3 -I - "$O/elab.log" "$v" <<'PYEOF' || rc=1
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE',
       'USEBEFOREDECL', 'PINMISSING', 'SELRANGE', 'WIDTHTRUNC', 'CASEINCOMPLETE', 'CASEOVERLAP')
def output_pin(i):
    # an instance's open pin: the message goes on with the port's own line; an open output harms nothing
    for l in lines[i + 1:i + 8]:
        if l[0] == '%': break
        if re.match(r'\s*\d+ \|\s*output\b', l): return True
    return False
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/gamate_elab.allow') if l.strip() and not l.startswith('#')]
allow = [a for a in allow if a[1] not in ('slang', 'yosys')]
n = fail = seen = 0
lines = open(sys.argv[1], errors='replace').read().splitlines()
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    seen += 1
    kind, tag, f, ln, text = m.groups()
    core = f and (f.startswith('rtl/') or f.startswith('de25/rtl') or f == 'Gamate.sv')
    if kind == 'Error' and 'Exiting due to' in text: continue
    if tag == 'PINMISSING' and output_pin(i): continue
    # !vector and vector ? a : b test the whole vector against 0: nothing is cut
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '): continue
    if kind == 'Error' or tag == 'IMPLICIT' or (core and tag in bad):
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit: hit[0][-1] += 1; n += 1; continue
        fail += 1; print('FAIL %s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
if sys.argv[2] != '0' and not fail: fail += 1; print('FAIL verilator exit %s with no error read' % sys.argv[2])
if not seen: fail += 1; print('FAIL no verilator message at all: was the design read?')
for a in allow:
    if not a[-1]: fail += 1; print('FAIL stale entry in gamate_elab.allow: ' + '|'.join(a[:3]))
print('verilator: %d allowed, %d failures' % (n, fail))
sys.exit(1 if fail else 0)
PYEOF
# slang and yosys read emu: Verilator reports neither a net used above its declaration nor one that two assigns drive.
# T65 is a black box here. yosys refuses video_freak's mix of = and <= on hinteger: changed in a copy, for this check only
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
cmp -s sys/video_freak.sv "$O/video_freak_y.sv" && { echo "FAILED: gamate_elab, video_freak.sv has changed"; exit 1; }
D=$(grep '^-D' "$O/elab.f" | tr '\n' ' ')
F=$(grep -vE '^-D|_nl\.v$|/wrap\.sv$|hps_subsys_bfm|^Gamate\.sv$|^rtl/gamate_top\.sv$' "$O/elab.f" | tr '\n' ' ')
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $D -I. -I$O -Isys/de25 -Isys"
emu() { # NAME GAMATE.SV GAMATE_TOP.SV: the findings go to $O/NAME.bad; true if there are none
	yosys -m slang -p "read_slang --ast-compilation-only $SL $F $O/t65_bb.sv $3 $2" > "$O/$1.slang.log" 2>&1 || :
	Y=$(echo "$F" | sed "s#sys/video_freak\.sv#$O/video_freak_y.sv#")
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL $Y $O/t65_bb.sv $3 $2; hierarchy; proc; check" \
		> "$O/$1.yosys.log" 2>&1 || :
	python3 -I - "$O/$1.slang.log" "$O/$1.yosys.log" > "$O/$1.bad" <<'PYEOF'
import re, sys
sl, ys = (open(f, errors='replace').read() for f in sys.argv[1:])
allow = {}
for l in open('tb/de25/gamate_elab.allow'):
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
for a in allow:
    if not allow[a]: print('stale entry in gamate_elab.allow: %s %s' % a)
PYEOF
	[ ! -s "$O/$1.bad" ]
}
if emu emu Gamate.sv rtl/gamate_top.sv; then echo "slang and yosys: no late, undriven or conflicting net in emu"
else rc=1; sed 's/^/FAIL /' "$O/emu.bad" | cut -c1-260 | head -40; fi
plant() { # NAME FILE WHAT_MUST_BE_REPORTED PYTHON_EDIT_OF_s
	python3 -I -c "
s = o = open('$2').read()
$4
assert s != o
open('$O/$1.sv', 'w').write(s)" || { echo "FAIL fault $1 did not apply"; rc=1; return; }
	if [ "$2" = Gamate.sv ]; then emu "$1" "$O/$1.sv" rtl/gamate_top.sv || :; else emu "$1" Gamate.sv "$O/$1.sv" || :; fi
	if grep -q "$3" "$O/$1.bad"; then echo "ok   fault caught: $1"; else echo "FAIL fault $1 not caught"; rc=1; fi
}
plant sdram_pins_driven_twice Gamate.sv 'conflicting drivers.*SDRAM' "s = s.replace('\`ifndef MISTER_DE25   // the con', '\`ifdef MISTER_DE25   // the con')"
plant ioctl_wait_undriven Gamate.sv 'ioctl_wait.*no driver' "s = s.replace('assign ioctl_wait = cart_busy & rom_download;', '')"
plant sys_ce_late rtl/gamate_top.sv "'sys_ce' used before" "s = s.replace('\`ifndef MISTER_DE25\nwire sys_ce', '\`ifdef MISTER_DE25\nwire sys_ce').replace('wire sys_ce = &sys_div;\n\`else', '\`else', 1)"
[ $rc = 0 ] && echo "PASSED: gamate_elab" || { echo "FAILED: gamate_elab"; exit 1; }
