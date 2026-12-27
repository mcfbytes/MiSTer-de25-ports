#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro of PC88_DE25.qsf, every Verilog file of de25/files_de25.qip, the
# framework's bench stubs for the IP, and the VHDL (the machine PC88MiSTer, sys/ascal.vhd) as GHDL's netlists.
#   verilator  the whole design: an error, an implicit net, or in the core a multiply driven, undriven, cut or narrower net, an open
#              input, a latch or a loop fails
#   slang      emu and the Verilog under the machine as IEEE 1800: a name used above its declaration, an assignment to a net
#   yosys      the same with the netlist: every bit that is used without a driver, or has two
# What tb/de25/pc88_elab.allow names is let pass, each with its reason. Elaboration only: nothing is simulated.
# usage: tb/de25/pc88_elab.sh [faults [N]]   faults: planted ones, or the N-th alone; each must fail by its own message
# Needs verilator 5, GHDL, yosys with slang. env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "pc88_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
if [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; then
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
		-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err"
	mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
fi
N=$O/machine; mkdir -p "$N"
vhd=$(sed -n 's/.*VHDL_FILE *\[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
if [ ! -s "$N/nl.v" ] || [ -n "$(find $vhd de25/files_de25.qip -newer "$N/nl.v")" ]; then
	rm -rf "$N"; mkdir -p "$N/s" "$N/w"
	# as in pc88_ghdl.sh: comments in ASCII only, `vmode` renamed, passes until nothing is left
	for f in $vhd; do LC_ALL=C tr -cd '\11\12\40-\176' < "$f" | sed 's/\bvmode\b/vmode_n/gI' > "$N/s/$(basename "$f")"; done
	G="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared --workdir=$N/w"
	todo=$(ls "$N"/s/*.vhd)
	while [ -n "$todo" ]; do
		left=; for f in $todo; do ghdl -a $G "$f" > "$N/log" 2>&1 || left="$left $f"; done
		[ "$left" != "$todo" ] || { cat "$N/log"; echo "FAILED: pc88_elab, GHDL:$left"; exit 1; }
		todo=$left
	done
	ghdl --synth $G --latches --out=verilog PC88MiSTer > "$N/nl.tmp" 2> "$N/err" || { grep -A3 error "$N/err"; echo "FAILED: pc88_elab, GHDL"; exit 1; }
	mv "$N/nl.tmp" "$N/nl.v"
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
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}};
assign locked = ~rst;
endmodule
'''
# the block RAM primitive under de25/rtl/ram_a5.sv, ports only
s = '''module altera_syncram #(parameter operation_mode = "",
	width_a = 8,
	widthad_a = 8,
	numwords_a = 256,
	width_b = 8,
	widthad_b = 8,
	numwords_b = 256,
	address_reg_b = "",
	outdata_reg_a = "",
	outdata_aclr_a = "",
	outdata_reg_b = "",
	outdata_aclr_b = "",
	clock_enable_input_a = "",
	clock_enable_input_b = "",
	clock_enable_output_a = "",
	clock_enable_output_b = "",
	read_during_write_mode_port_a = "",
	read_during_write_mode_mixed_ports = "",
	power_up_uninitialized = "",
	init_file = "",
	ram_block_type = "",
	intended_device_family = "",
	lpm_type = "") (
input wire clock0,
input wire clock1,
input wire wren_a,
input wire [widthad_a-1:0] address_a,
input wire [widthad_b-1:0] address_b,
input wire [width_a-1:0] data_a,
output wire [width_a-1:0] q_a,
output wire [width_b-1:0] q_b);
assign q_a = data_a; assign q_b = 0;
endmodule
'''
open(O + '/pc88_syncram.sv', 'w').write(s)
# the machine: GHDL's netlist behind a wrapper with each port spelled as PC8801SR.sv spells it
nl = open(O + '/machine/nl.v').read()
nl, n = re.subn(r'(?mi)^module pc88mister\b', 'module pc88mister_nl', nl)
assert n == 1
# GHDL keeps the letter case of a component's name and ports, but not of its generics
for mod in ('pc88_ram1w1r', 'a5_tdp'):
    nl = re.sub(r'(?ms)^  %s #\(.*?\n?\) *\n? *\w+ \(' % mod, lambda m: re.sub(r'\.(\w+)\(', lambda g: '.' + g.group(1).upper() + '(', m.group(0)), nl)
nl = re.sub(r'(?m)^  JT(03|OPNA)\b', lambda m: '  jt' + m.group(1).lower(), nl)
# escaped names such as `\\i_cpu.dv ` stop yosys
nl = re.sub(r'\\(\w*[^\w\s]\S*)(?=\s)', lambda m: re.sub(r'\W', '_', m.group(1)) + '__esc', nl)
open(O + '/pc88_nl.v', 'w').write('`begin_keywords "1364-2005"\n' + nl + '`end_keywords\n')
hdr = re.search(r'(?ms)^module pc88mister_nl\s*\((.*?)\);', nl).group(1)
ports = {m.group(3).lower(): m.groups() for m in re.finditer(r'(input|output|inout)\s+(\[[^]]+\])?\s*(\w+)', hdr)}
u = open('PC8801SR.sv', encoding='latin1').read().replace('\r', '')
u = re.sub(r'`ifndef MISTER_DE25\s.*?`endif', '', u, flags=re.S)
u = re.sub(r'(`ifdef MISTER_DE25\b[^`]*)`else\b[^`]*`endif', r'\1', u)   # what the DE25 build reads
i = re.search(r'(?m)^PC88MiSTer\b', u).start()
used = {x.lower(): x for x in re.findall(r'\.(\w+)\s*\(', u[i:u.index(');', i)])}
assert set(used) <= set(ports), set(used) - set(ports)
t += 'module PC88MiSTer (\n%s\n);\npc88mister_nl nl(%s);\nendmodule\n' % (
    ',\n'.join('  %s wire %s %s' % (d, r or '', used.get(k, k)) for k, (d, r, _) in ports.items()),
    ', '.join('.%s(%s)' % (p, used.get(k, k)) for k, (_, _, p) in ports.items()))
open(O + '/pc88_stubs.sv', 'w').write(t)
qsf = open('PC88_DE25.qsf').read()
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
bench = [O + '/pc88_stubs.sv', O + '/pc88_syncram.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', O + '/pc88_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/pc88_elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
print('pc88_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
judge() { # FAULT: reads the design of $O/pc88_elab.f; the findings of a planted fault do not depend on the allow file being used up
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -I. -I"$O" -Isys/de25 -Isys \
		--top-module de25_top -f "$O/pc88_elab.f" > "$O/pc88_elab.log" 2>&1 || :
	# emu alone for the other two; video_freak is a box for yosys, as it takes no register written by both kinds of assignment
	SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu -I. -I$O -Isys/de25 -Isys $(grep -vE 'de25/de25_top\.sv|hps_subsys_bfm|ascal' "$O/pc88_elab.f" | tr '\n' ' ')"
	yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || :
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || :
	python3 -I tb/de25/pc88_elab.py "$O" ${1:-}
}
if [ "${1:-}" != faults ]; then judge; exit; fi
cp "$O/pc88_elab.f" "$O/base.f"; O0=$O; n=0
rm -f "$O0"/f[0-9]*.res
while IFS='|' read -r what file want edit; do
	n=$((n + 1)); [ -z "${2:-}" ] || [ "$2" = $n ] || continue
	( # all at once; about 2 GB each
		O=$O0/f$n; rm -rf "$O"; mkdir -p "$O/fault/$(dirname "$file")"; cp "$O0/build_id.v" "$O/"
		sed "$edit" "$file" > "$O/fault/$file"
		if cmp -s "$file" "$O/fault/$file" || ! grep -qx "$file" "$O0/base.f"; then echo "FAIL fault $what: nothing planted"; exit; fi
		sed "s#^$file\$#$O/fault/$file#" "$O0/base.f" > "$O/pc88_elab.f"
		if judge fault > "$O/out" 2>&1; then echo "FAIL fault $what: not found"
		elif grep -qE "^FAIL $want" "$O/out"; then echo "ok   fault $what: $(grep -m1 -E "^FAIL $want" "$O/out" | cut -c6-150)"
		else echo "FAIL fault $what: not by its own message"; head -5 "$O/out"; fi
	) < /dev/null > "$O0/f$n.res" 2>&1 &
done <<'EOF'
undriven|PC8801SR.sv|yosys emu.*ldr_ack|/\.LOADER_ACK(/d
no declaration|PC8801SR.sv|IMPLICIT.*ldr_ack|s/^wire        ldr_ack;//
two drivers|PC8801SR.sv|yosys emu.*VGA_SL|s/^assign VGA_SL.*/&\nassign VGA_SL = {2{ce_pix}};/
late in a generate|rtl/sound/jt12/hdl/jt12_top.v|slang rtl/sound/jt12/hdl/jt12_top.v.*opna_enable_A|s/MISTER_DE25/PC88_DE10_TEXT/
narrow|PC8801SR.sv|WIDTHTRUNC PC8801SR.sv.*img_mounted|s/^wire *\[4:0\] *img_mounted;/wire [3:0] img_mounted;/
open input|PC8801SR.sv|PINMISSING PC8801SR.sv.*'sysrtc'|s/^\t\.sysrtc(sysrtc),\(.*\)$/\1/
EOF
wait
cat "$O0"/f[0-9]*.res
k=$(grep -h '^ok ' "$O0"/f[0-9]*.res | wc -l)
if [ "$k" = 6 ] || [ -n "${2:-}" -a "$k" = 1 ]; then echo "PASSED: pc88_elab faults, $k found"; else echo "FAILED: pc88_elab faults"; exit 1; fi
