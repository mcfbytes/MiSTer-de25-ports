#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro and search path of PCjr_DE25.qsf, every Verilog file of de25/de25.qip
# and de25/files_de25.qip, the framework's bench stubs for the IP, and uart_16750 and sys/ascal.vhd as GHDL's netlists.
# Verilator reads it all with -Wall: an error, an implicit net, or an undriven, multiply driven, cut or wrongly assigned
# net, an open input, a latch or a loop in the core fails. slang then reads emu by the letter of IEEE 1800 (a name used
# above its declaration fails) and yosys names every bit of emu with no driver or with two. Allowed hits, each with its
# reason, are in tb/de25/pcjr_elab.allow. Planted faults must fail with the message they cause. Nothing is simulated.
# Needs verilator 5, GHDL 4 and yosys with slang on PATH. env: DE25_TB_OUT (default tb/out/de25), ELAB_ALL=1 prints all hits
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_elab; rm -rf "$O"; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "pcjr_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
G="--std=08 -frelaxed -fsynopsys -Wno-hide --workdir=$O"
U=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \.\.\/\([^ ]*\) .*/\1/p' de25/files_de25.qip)
# shellcheck disable=SC2086
ghdl -a $G $U
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog uart_16750 > "$O/uart_nl.v" 2> "$O/uart.err" ||
	{ cat "$O/uart.err"; echo "FAILED: pcjr_elab, uart_16750"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal.err" ||
	{ cat "$O/ascal.err"; echo "FAILED: pcjr_elab, ascal"; exit 1; }
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]

def netlist(f, name):
    # renames the module NAME (in any letter case) to NAME_nl and returns its ports: (direction, range, port)
    s = open(f).read()
    s, n = re.subn(r'(?im)^module\s+\\?%s\b' % name, 'module %s_nl' % name, s, count=1)
    assert n == 1, name
    # GHDL's netlist is Verilog-2005, where SystemVerilog's words are names
    open(f, 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
    hdr = re.search(r'^module %s_nl\s*\((.*?)\);' % name, s, re.M | re.S).group(1)
    return [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]

p = netlist(O + '/ascal_nl.v', 'ascal')
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % x for x in p), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n) for _, _, n in p), 'endmodule']
# uart_16750 in rtl/uart's port spelling
p = netlist(O + '/uart_nl.v', 'uart_16750')
w += ['module uart_16750 (', ',\n'.join('  %s wire %s %s' % (d, r, n.upper()) for d, r, n in p), ');',
      'uart_16750_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n.upper()) for _, _, n in p), 'endmodule']
open(O + '/wrap.sv', 'w').write('\n'.join(w) + '\n')
# this core's two PLLs in place of the stubs' one-output de25_pll_core
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', open('tb/de25/de25_stubs.sv').read(), flags=re.M | re.S)
assert n == 1 and 'module de25_pll_vid' not in t
t += '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}};
assign locked = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign {outclk_0, outclk_1} = {2{refclk}};
assign locked = ~rst;
endmodule
// Altera's RAM macro, with the parameters and pins de25/rtl/ram_a5.sv gives it
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 1, width_b = 1, widthad_b = 1,
	numwords_b = 1, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "") (input wire clock0, input wire clock1,
	input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a,
	input wire [widthad_b-1:0] address_b,
	output reg [width_b-1:0] q_b);
reg [width_a-1:0] m [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) m[address_a] <= data_a;
	q_a <= m[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : g always @(posedge clock1) q_b <= m[address_b]; end else assign q_b = 0; endgenerate
endmodule
'''
open(O + '/stubs.sv', 'w').write(t)
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', open('PCjr_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
def qip(path):
    out = []
    for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+) \]', open(path).read(), re.M):
        f = 'de25/' + m.group(1)
        out.append(re.sub(r'^de25/\.\./', '', f))
    return out
fw, core = qip('de25/de25.qip'), qip('de25/files_de25.qip')
assert 'PCjr.sv' in core and 'de25/de25_top.sv' in fw, 'file lists not read'
bench = [O + '/stubs.sv', O + '/wrap.sv', O + '/ascal_nl.v', O + '/uart_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH (\S+)', open('PCjr_DE25.qsf').read(), re.M)
open(O + '/inc', 'w').write(' '.join('-I' + i for i in ['.', O] + inc + ['sys/de25', 'sys']))
open(O + '/slang.f', 'w').write('\n'.join(['-D' + d for d in defs] + [O + '/stubs.sv', O + '/wrap.sv', O + '/uart_nl.v', O + '/ascal_nl.v'] + fw + core) + '\n')
print('pcjr_elab: %d macros, %d framework files, %d files of the core\'s list' % (len(defs), len(fw), len(core)))
PYEOF
cat > "$O/judge.py" <<'PYEOF'
import os, re, sys
# judge.py NAME FILE COPY: reads NAME.lint, NAME.slang and NAME.check; COPY is the path used for FILE
name, orig, copy = sys.argv[1:4]
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE',
       'USEBEFOREDECL', 'SELRANGE', 'WIDTHTRUNC', 'CASEINCOMPLETE', 'CASEOVERLAP', 'ASSIGNIN', 'MODDUP', 'PINMISSING')
def log(kind): return open(name + '.' + kind, errors='replace').read().replace(copy, orig)
allow = [l.rstrip('\n').split('|') + [0] for l in open('tb/de25/pcjr_elab.allow') if l.strip() and not l.startswith('#')]
for a in allow: assert len(a) == 5, a
n = 0; out = []
def judge(f, tag, text, line):
    global n
    hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
    if hit: hit[0][-1] += 1; n += 1
    else: out.append(line[:260])
lines = log('lint').splitlines(); seen = 0
def output_pin(i):
    # the message goes on with the port's own line; an open output harms nothing
    for l in lines[i + 1:i + 9]:
        if l[0] == '%': break
        if re.match(r'\s*\d+ \|\s*output\b', l): return True
    return False
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    seen += 1
    kind, tag, f, ln, text = m.groups()
    core = f and (f.startswith(('rtl/', 'de25/rtl')) or f == 'PCjr.sv')
    if kind == 'Error' and 'Exiting due to' in text: continue
    if tag == 'PINMISSING' and output_pin(i): continue
    # !vector and vector ? a : b test the whole vector against 0: nothing is cut
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '): continue
    # the source line under the message names the net that verilator's text leaves out
    src = re.match(r'\s*\d+ \|(.*)', lines[i + 1] if tag and not re.match(r'\s+: ', lines[i + 1]) else lines[min(i + 2, len(lines) - 1)])
    text += ' :: ' + ' '.join(src.group(1).split()) if src else ''
    # a net narrower than the output port that drives it is WIDTHEXPAND to verilator
    if kind == 'Error' or tag == 'IMPLICIT' or (core and (tag in bad or (tag == 'WIDTHEXPAND' and 'utput port' in text))):
        judge(f, tag or kind, text, '%s %s:%s: %s' % (tag or kind, f, ln, text))
if not seen: out.append('verilator said nothing')
s = log('slang')
if not re.search(r'^Build (succeeded|failed)', s, re.M): out.append('slang did not finish: ' + s[-200:])
for m in filter(None, (re.match(r'(?:\./)?(\S+?):(\d+)(?::\d+)?: error: (.*)', x, re.I) for x in s.splitlines())):
    judge(m.group(1), 'SLANG', m.group(3), 'slang %s:%s: %s' % m.groups())
s = log('check')
if len(re.findall(r'Found and reported (\d+) problems', s)) != 2: out.append('yosys check did not finish: ' + (re.findall(r'^.*ERROR.*$', s, re.M) or [s[-200:]])[0])
a, b = (s.split('Executing FLATTEN pass', 1) + [''])[:2]
# the second check, of emu flattened, adds double drivers and loops through modules; open pins are PINMISSING's
for x in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', a, re.M) + re.findall(
        r'^Warning: ((?:multiple|found logic loop|Drivers).*)$', b, re.M): judge('emu', 'CHECK', x, 'check ' + x)
for a in allow:
    if not a[-1]: out.append('stale entry in pcjr_elab.allow: ' + '|'.join(a[:3]))
for l in (out if os.environ.get("ELAB_ALL") else out[:60]): print('FAIL ' + l)
print('%s: %d allowed, %d failures' % (os.path.basename(name), n, len(out)))
open(name + '.bad', 'w').write('\n'.join(out) + '\n')
sys.exit(1 if out else 0)
PYEOF
INC=$(cat "$O/inc")
PKGS="rtl/KFPC-XT/HDL/KF8237/HDL/KF8237_Common_Package.svh rtl/KFPC-XT/HDL/KF8259/HDL/KF8259_Common_Package.svh"
elab() { # NAME FILE COPY: all three tools with COPY read in place of FILE
	sed "s#^$2\$#$3#" "$O/elab.f" > "$O/$1.f"; sed "s#^$2\$#$3#" "$O/slang.f" > "$O/$1.sf"
	grep -qxF "$3" "$O/$1.f" && grep -qxF "$3" "$O/$1.sf" || { echo "FAIL $3 is not in a file list"; return 1; }
	# shellcheck disable=SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME $INC --top-module de25_top -f "$O/$1.f" > "$O/$1.lint" 2>&1 || :
	S="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $INC $(tr '\n' ' ' < "$O/$1.sf")"
	yosys -m slang -p "read_slang --ast-compilation-only $S" > "$O/$1.slang" 2>&1 || :
	# this front end also stops at a package's static functions: copies with "function automatic" (they keep no state)
	for g in $PKGS; do sed 's/^\( *\)function \(automatic \)*/\1function automatic /' "$g" > "$O/$(basename "$g").sv"
		S=$(printf '%s' "$S" | sed "s# $g # $O/$(basename "$g").sv #"); done
	# video_freak is a black box here: this front end refuses its mixed assignments; verilator reads it above
	yosys -m slang -p "read_slang --allow-use-before-declare --blackboxed-module video_freak --keep-hierarchy $S; proc; check; flatten; check" > "$O/$1.check" 2>&1 || :
	python3 -I "$O/judge.py" "$O/$1" "$2" "$3"
}
rc=0
elab base PCjr.sv PCjr.sv || rc=1
fault() { # NAME FILE MESSAGE PYTHON-EDIT-OF-s: the edited copy keeps its file name
	mkdir -p "$O/f_$1.d"; c="$O/f_$1.d/$(basename "$2")"
	python3 -I -c "
s = o = open('$2', newline='').read()
$4
assert s != o
open('$c', 'w', newline='').write(s)" || { echo "FAIL fault $1 did not apply"; rc=1; return; }
	ELAB_ALL=1 elab "f_$1" "$2" "$c" > "$O/f_$1.out" || :
	if grep -qE "^FAIL $3" "$O/f_$1.out"; then printf '%s\n' "ok   fault caught: $1: $(grep -m1 -E "^FAIL $3" "$O/f_$1.out" | cut -c6-150)"
	else echo "FAIL fault $1 not caught"; head -5 "$O/f_$1.out"; rc=1; fi
}
fault late_in_a_macro rtl/common/MSMouseWrapper.v "slang .*'PS2Tr_STM' used before" "s = s.replace('ifdef MISTER_DE25', 'ifdef XX').replace('ifndef MISTER_DE25', 'ifdef MISTER_DE25')"
fault two_drivers PCjr.sv 'check multiple.*gamma_bus' "s = s.replace('    assign gamma_bus[21]  ', '    assign gamma_bus[21] = 1\'b0;\n    assign gamma_bus[21]  ', 1)"
fault no_driver rtl/8088/mcl86_eu_core.v 'UNDRIVEN.*system_signals' "s = s.replace('assign system_signals[15:14] = 2\'b00;', '')"
fault narrow_net PCjr.sv "WIDTHEXPAND.*'ioctl_data'" "s = s.replace('wire [15:0] ioctl_data;', 'wire [14:0] ioctl_data;')"
fault not_declared PCjr.sv '(IMPLICIT|Error|slang).*ioctl_wait' "s = s.replace('    reg         ioctl_wait;', '')"
[ $rc = 0 ] && echo "PASSED: pcjr_elab" || { echo "FAILED: pcjr_elab"; exit 1; }
