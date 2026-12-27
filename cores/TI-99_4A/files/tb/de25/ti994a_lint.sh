#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of Ti994a_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the VHDL as GHDL's netlists (ti994a_ghdl.sh; sys/ascal.vhd as tb/de25/top.sh builds it), the IP as
# stubs. Verilator reads all of it; then slang (a name used above its declaration) and yosys (no driver, two drivers, a loop)
# read emu with the VHDL's netlist (video_freak as a black box: yosys refuses framework text in it). A finding in the core's own files fails unless tb/de25/ti994a_lint.allow lists it.
# usage: tb/de25/ti994a_lint.sh [adc|all|faults]
#   adc: with TI994A_TAPE_ADC and sys/ltc2308.sv, only once the framework has fix C22 (de25/NOTES.md)
#   all: prints the allowed findings too; faults: planted faults, each must fail with its own message
# env: DE25_TB_OUT; FAULT, "FILE|sed script" for a scratch copy of FILE (the faults arm sets it); verilator, ghdl, yosys with slang
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "ti994a_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
if [ "${1:-}" = faults ]; then
	L=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/ti994a_lint_faults; rm -rf "$L"; mkdir -p "$L"; n=0
	try() { # NAME MESSAGE FAULT
		if FAULT=$3 DE25_TB_OUT=$L/$1 sh tb/de25/ti994a_lint.sh > "$L/$1.log" 2>&1; then echo "FAIL fault $1: not found"
		elif grep -qE "^FAIL .*$2" "$L/$1.log"; then echo "ok   fault $1: $(grep -m1 -E "^FAIL .*$2" "$L/$1.log" | cut -c1-170)"
		else echo "FAIL fault $1: failed, but without $2"; tail -3 "$L/$1.log"; fi
	}
	while IFS='#' read -r name want f; do
		n=$((n + 1)); mkdir -p "$L/$name"
		try "$name" "$want" "$f" > "$L/$name.txt" & [ $((n % 4)) != 0 ] || wait
	done <<'EOF'
no_declaration#IMPLICIT.*cpu_paused#Ti994a.sv|/^wire  *cpu_paused;/d
no_driver#UNDRIVEN.*vga_de|yosys .*vga_de.* no driver#Ti994a.sv|s/\.VGA_DE(vga_de)/.VGA_DE()/
input_open#PINMISSING.*clk_en_10m7_i#Ti994a.sv|/\.clk_en_10m7_i(ce_10m7),/d
wrong_pin#PINNOTFOUND.*paused_x#Ti994a.sv|s/\.paused_o(cpu_paused)/.paused_x(cpu_paused)/
narrow_vhdl_port#WIDTH.*cart_type_i#Ti994a.sv|s/\.cart_type_i({1'b0, cart_type})/.cart_type_i(cart_type)/
narrow_net#WIDTH.*rgb_r_o#Ti994a.sv|s/^wire \[7:0\] R,G,B;/wire [6:0] R; wire [7:0] G,B;/
two_assigns#conflicting drivers.*VGA_F1#Ti994a.sv|s/^assign VGA_F1 = 0;/&\nassign VGA_F1 = vga_de;/
two_always#MULTIDRIVEN.*pause#Ti994a.sv|s/^wire load_nv = status\[60\];/&\nalways @(posedge CLK_50M) pause <= RESET;/
late_use#slang .*cpu_paused.*before its declaration#Ti994a.sv|/^wire  *cpu_paused;/d;s/^wire ar = status\[1\];/&\nwire cpu_paused;/
late_use_sdram#slang .*dq_oe.*before its declaration#de25/rtl/sdram_a5.sv|s/^endmodule/reg dq_oe;\n&/;/^reg  *dq_oe *=/d
floppy_net_open#UNDRIVEN rtl.*sd_lba_fd1#rtl/fdc1772/fdc1772.sv|s/^\(.*\)\bsd_lba_fd1 *<\?=.*;/\1;/
latch#LATCH.*'lat'#Ti994a.sv|s/^wire ar = status\[1\];/&\nreg lat; always @* if(ar) lat = scandoubler;/
EOF
	wait; cat "$L"/*.txt
	[ "$(cat "$L"/*.txt | grep -c '^ok ')" = $n ] && echo "PASSED: ti994a_lint faults, $n found" || { echo "FAILED: ti994a_lint faults"; exit 1; }
	exit 0
fi
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/ti994a_lint; mkdir -p "$O"
sh tb/de25/ti994a_ghdl.sh netlist "$O/core_nl.vg"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" "${1:-}" <<'EOP'
import os, re, subprocess, sys
O, adc = sys.argv[1], sys.argv[2] == 'adc'
# the framework's stubs with a two-output de25_pll_core, a RAM block, and ram_a5.vhd's spram as Verilog
s = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert t != s
open(O + '/stubs.sv', 'w').write(t + '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign locked = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
module spram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ", mem_name = "MEM")
	(input wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data = 0,
	input wire enable = 1'b1, input wire wren = 1'b0, output wire [data_width-1:0] q, input wire cs = 1'b1);
a5_spram_sz #(addr_width, data_width, 2**addr_width, mem_init_file, mem_name) ram(.*);
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'Ti994a.sv' in files and 'de25/rtl/sdram_a5.sv' in files
if adc and 'sys/ltc2308.sv' not in files: files.insert(0, 'sys/ltc2308.sv')
if os.environ.get('FAULT'):   # the copy keeps its path below $O/planted, so that every message names it as usual
    f, sed = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', sed, f], capture_output=True, text=True, check=True).stdout
    if new == open(f).read(): sys.exit('the fault changes nothing in ' + f)
    os.makedirs(O + '/planted/' + os.path.dirname(f), exist_ok=True); open(O + '/planted/' + f, 'w').write(new)
    files[files.index(f)] = O + '/planted/' + f
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('Ti994a_DE25.qsf').read(), re.M)
if adc and 'TI994A_TAPE_ADC=1' not in defs: defs.append('TI994A_TAPE_ADC=1')
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
# the netlist for yosys: Verilog 2005, and no name of the form \\a.b , which is what yosys itself makes when it flattens
n = open(O + '/core_nl.vg').read()
n = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', n)
open(O + '/core_y.v', 'w').write('`begin_keywords "1364-2005"\n' + n + '`end_keywords\n')
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: ti994a_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
# the core's netlist (.vg) is read as Verilog 2005
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ \
	+1364-2005ext+vg $(cat "$O/defs") -I"$O" -I. -Irtl/tipi -Ide25 -Isys/de25 -Isys --top-module de25_top \
	tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" $(cat "$O/files") "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/core_nl.vg" > "$O/lint.log" 2>&1 || true
SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $(cat "$O/defs") -I$O -I. -Irtl/tipi -Ide25 -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/stubs.sv $O/core_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; check; flatten; check" > "$O/yosys.log" 2>&1 || true
python3 -I - "$O" "${1:-}" <<'EOP' || { echo "FAILED: ti994a_lint"; exit 1; }
import os, re, sys
O, show = sys.argv[1], sys.argv[2] == 'all'
# a planted copy goes by the file's own name; a tool may print it from here or from /
rd = lambda n: re.sub(r'[^\s\'"(]*/planted/', '', open(O + '/' + n, errors='replace').read()).replace(os.getcwd() + '/', '')
v, s, y = rd('lint.log'), rd('slang.log'), rd('yosys.log')
fail = []
if '%Warning' not in v: fail.append('verilator wrote no warning at all: ' + v[-300:])
if not re.search(r'^Build (succeeded|failed)', s, re.M): fail.append('slang did not run: ' + s[-300:])
if not re.search(r'^Found and reported \d+ problems', y, re.M): fail.append('yosys did not reach its check: ' + y[-300:])
allow = []   # CODE FILE REGEX  # reason
for n, l in enumerate(open('tb/de25/ti994a_lint.allow'), 1):
    if l.strip() and l[0] != '#':
        m = re.match(r'(\S+) +(\S+) +(.*?) +# +(\S.*)$', l)
        if not m: sys.exit('ti994a_lint.allow:%d: want CODE FILE REGEX # reason' % n)
        allow.append([m.group(1), m.group(2), re.compile(m.group(3)), 0, n])
def look(code, file, msg):
    for a in allow:
        if a[0] == code and a[1] == file and a[2].search(msg):
            a[3] += 1
            if show: print('allowed %s %s: %s' % (code, file, msg))
            return
    fail.append('%s %s: %s' % (code, file, msg))
CODES = 'IMPLICIT|PINNOTFOUND|PINMISSING|PINCONNECTEMPTY|UNDRIVEN|MULTIDRIVEN|LATCH|WIDTH\\w*|SELRANGE|BLKANDNBLK|PROCASSWIRE|UNOPTFLAT|CASEINCOMPLETE|COMBDLY|MODDUP|ASCRANGE|CASEOVERLAP|INFINITELOOP|UNSIGNED|CMPCONST'
OWN = r'Ti994a\.sv|de25/rtl/|rtl/|fpga/'
lines = v.split('\n'); seen = set(); total = easy = 0
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:([^:]+):(\d+):\d+: )?(.*)', l)
    if not m: continue
    kind, code, f, no, msg = m.groups(); f = f or ''
    total += 1
    if code in ('PINMISSING', 'PINCONNECTEMPTY'):   # the port's own line tells the direction
        near = ' '.join(lines[i:i + 8])
        if re.search(r'\boutput\b', near): continue
    if kind == 'Error' or (re.fullmatch(CODES, code or '') and re.match(OWN, f)):
        # by the language's own rules, not a cut or an open net: a shorter operand is filled up inside an expression, and
        # a vector as a condition is "not zero". At a port both count.
        if 'port connection' not in msg and (code == 'WIDTHEXPAND' or msg.startswith('Logical operator')): easy += 1; continue
        k = (code, f, no, msg)
        if k not in seen: seen.add(k); look(code or 'ERROR', f, 'line %s: %s' % (no, msg))
for l in s.split('\n'):
    m = re.match(r'(.*?):(\d+): ERROR: (.*)', l)
    if m: look('slang', m.group(1), 'line %s: %s' % (m.group(2), m.group(3)))
    elif 'ERROR' in l: look('slang', '-', l)
yl = y.split('\n'); ylines = set()
for i, l in enumerate(yl):
    if re.search(r'ERROR:|conflicting drivers|used but has no driver|logic loop', l):
        ylines.add(re.sub(r'\s+', ' ', re.sub(r' \[\d+\](?= is used|:?$)', '', l.strip())))   # a bus once, not a line per bit
for l in sorted(ylines): look('yosys', '-', l)
print('verilator: %d messages, %d of them operands filled up or vectors as conditions; slang and yosys ran' % (total, easy))
for a in allow:
    if not a[3] and not os.environ.get('FAULT'): fail.append('ti994a_lint.allow:%d allows nothing any more' % a[4])
for x in fail[:400 if show else 60]: print('FAIL ' + x)
sys.exit(1 if fail else 0)
EOP
echo "PASSED: ti994a_lint${1:+ $1}"
