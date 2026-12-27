#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core (its macros, its file list, GHDL's netlists of the CPU and ascal, stubs for the IP): an
# error, or an implicit, undriven or multiply driven net, latch, loop, cut width or open input in the core fails, less sv_elab.allow.

# usage: tb/de25/sv_elab.sh [--faults]   (then planted faults that must be reported). Needs verilator 5, GHDL 4, yosys with slang. env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "sv_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
if [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; then
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
		-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err"
	mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
fi
# the CPU, from the files the qip lists, in its order, read as VHDL-93 as Quartus reads them
vhd=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \([^ ]*\) .*/\1/p' de25/files_de25.qip | sed -e 's|^\.\./||' -e t -e 's|^|de25/|')
# shellcheck disable=SC2086
ghdl --synth --std=93c -fsynopsys -frelaxed --out=verilog $vhd -e r65c02_tc > "$O/sv_cpu_nl.v" 2> "$O/sv_cpu_nl.err" ||
	{ echo "sv_elab.sh: GHDL refuses the CPU: $O/sv_cpu_nl.err" >&2; exit 1; }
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
# the stubs' one-output de25_pll_core becomes this core's; and the one altera_syncram form ram_a5.sv makes here
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t += '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}};
assign locked = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "", outdata_aclr_a = "",
	clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "", width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "",
	outdata_reg_b = "", outdata_aclr_b = "", clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a, output reg [width_a-1:0] q_a,
	input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
'''
open(O + '/sv_stubs.sv', 'w').write(t)
qsf = open('SuperVision_DE25.qsf').read()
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
bench = [O + '/sv_stubs.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', O + '/sv_cpu_nl.v', 'tb/de25/hps_subsys_bfm.sv']
open(O + '/sv_elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
print('sv_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
lint() { # FLIST LOG
	rc=0
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys/de25 -Isys \
		--top-module de25_top -f "$1" > "$2" 2>&1 || rc=$?
	echo "sv_elab: verilator exit $rc, $(grep -c '^%Warning' "$2" || true) warnings, $(grep -c '^%Error' "$2" || true) errors"
}
cat > "$O/sv_elab_judge.py" <<'PYEOF'
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'WIDTHTRUNC')
log, ghdl, plant = sys.argv[1:4]
allow = []
for l in open('tb/de25/sv_elab.allow'):
    if l.strip() and not l.startswith('#'):
        allow.append(l.rstrip('\n').split('|') + [0])
src = {}
def lines(f):
    if f not in src: src[f] = open(f, errors='replace').read().split('\n')
    return src[f]
def is_input(f, ln, pin):
    """The open pin of the instance at f:ln: False only if the module's own text says it is an output."""
    n = int(ln) - 1
    while n >= 0:
        m = re.match(r'\s*(\w+)\s*(?:#\s*\(|\w+\s*(?:\(|$))', lines(f)[n])
        if m and m.group(1) not in ('if', 'else', 'end', 'begin', 'assign'): break
        n -= 1
    for g in files:
        t = '\n'.join(lines(g)); k = re.search(r'^\s*module\s+%s\b.*?^\s*endmodule' % m.group(1), t, re.M | re.S)
        if k: return not re.search(r'\boutput\b[^;,()]*(?:,\s*(?!input\b|inout\b)\w+\s*)*,?\s*\b%s\b' % pin, re.sub(r'//[^\n]*', '', k.group(0)))
    return True
files = [l.strip() for l in open(sys.argv[4]) if not l.startswith('-')]
n = fail = 0
seen = set()
for l in open(log, errors='replace'):
    m = re.match(r'%Yosys-(\w+): (\S+?):(\d+):(?:\d+:)? (.*)', l)
    if m:
        tag, f, ln, text = m.groups()
        if plant != '-' and '/sv_plant/' in f: f = plant
        if f.startswith('sys/'): continue                    # the framework's own text
        text = re.sub(r' \[\d+\]:?$', '', text)
        if (tag, f, text) in seen: continue                  # a line for each bit
        seen.add((tag, f, text))
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit: hit[0][-1] += 1; n += 1; continue
        fail += 1; print('FAIL %s %s:%s: %s' % (tag, f, ln, text[:200])); continue
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    kind, tag, f, ln, text = m.groups()
    real = f
    if f and f.endswith('/sv_cpu_nl.v'): f = 'sv_cpu_nl.v'   # the CPU, as GHDL wrote it
    if plant != '-' and f and '/sv_plant/' in f: f = plant   # a planted copy stands for its original
    core = f and (f == 'sv_cpu_nl.v' or f.startswith('rtl/') or f.startswith('de25/rtl') or f == 'Supervision.sv')
    if kind == 'Error' and 'Exiting due to' in text: continue
    if core and tag == 'PINMISSING':
        pin = re.search(r"'(\w+)'", text).group(1)
        if not is_input(real, ln, pin): continue
    # an output cut by a narrow net is WIDTHEXPAND to verilator
    elif core and tag == 'WIDTHEXPAND' and text.startswith('Output port'): pass
    elif not (kind == 'Error' or tag == 'IMPLICIT' or (core and tag in bad)): continue
    hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
    if hit: hit[0][-1] += 1; n += 1; continue
    fail += 1; print('FAIL %s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
# what GHDL itself says of the CPU's VHDL (entry: file|GHDL|text|reason)
for l in open(ghdl, errors='replace'):
    m = re.match(r'(\S+?):(\d+):\d+:\s*(.*)', l)
    if not m or not re.search(r'latch|\bloop|no assignment|never assigned|undriven|multiple|error', m.group(3), re.I): continue
    hit = [a for a in allow if a[0] == m.group(1) and a[1] == 'GHDL' and a[2] in m.group(3)]
    if hit: hit[0][-1] += 1; n += 1; continue
    fail += 1; print('FAIL GHDL %s:%s: %s' % (m.group(1), m.group(2), m.group(3)[:200]))
for a in allow:
    if not a[-1] and plant == '-': fail += 1; print('FAIL stale entry in sv_elab.allow: ' + '|'.join(a[:3]))
print('%s: sv_elab, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', n, fail))
sys.exit(1 if fail else 0)
PYEOF
# verilator is silent about a net used above its declaration and about two assigns on one net: slang and yosys read emu again.
# The CPU, hps_io and video_freak are boxes there; the log goes to the end of verilator's as %Yosys lines.
awk '/^module r65c02_tc$/{p=1} p{print} p&&/\);/{exit}' "$O/sv_cpu_nl.v" > "$O/sv_cpu_box.v"; echo endmodule >> "$O/sv_cpu_box.v"
drivers() { # FLIST LOG
	src=$(grep -E '^(sys/|rtl/|de25/rtl/|Supervision\.sv|.*/sv_plant/)' "$1" | tr '\n' ' ')
	o="$(grep '^-D' "$1" | tr '\n' ' ') -I . -I $O -I sys -I sys/de25 --std 1800-2017 --unroll-limit 200000 --keep-hierarchy --top emu"
	o="$o --blackboxed-module r65c02_tc --blackboxed-module hps_io --blackboxed-module video_freak $O/sv_cpu_box.v $O/sv_stubs.sv $src"
	yosys -q -m slang -p "read_slang --error-limit 0 $o" 2>&1 | sed -n "s/^\([^ ]*\): ERROR: \(identifier .* used before its declaration.*\)/%Yosys-USEDBEFORE: \1: \2/p; s/^ERROR: \(too many errors.*\)/%Yosys-FAILED: -:0: \1/p" >> "$2"
	yosys -q -m slang -p "read_slang --allow-use-before-declare $o; proc; check; select -assert-any emu*" > "$2.y" 2>&1 || echo "%Yosys-FAILED: -:0: $(grep -m1 ERROR "$2.y")" >> "$2"
	sed -n "s/^Warning: \(.*\(no driver\|conflicting drivers\|logic loop\).*\)/%Yosys-DRIVER: -:0: \1/p" "$2.y" >> "$2"
}
lint "$O/sv_elab.f" "$O/sv_elab.log"; drivers "$O/sv_elab.f" "$O/sv_elab.log"
python3 -I "$O/sv_elab_judge.py" "$O/sv_elab.log" "$O/sv_cpu_nl.err" - "$O/sv_elab.f"
[ "${1:-}" = --faults ] || exit 0
mkdir -p "$O/sv_plant"; f=0
plant() { # NAME FILE TAG IDENTIFIER SED (DRIVER messages carry no file): the fault must apply, and be reported by that tag on that identifier
	b="$O/sv_plant/$(basename "$2")"; sed -E "$5" "$2" > "$b"
	if cmp -s "$b" "$2"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	sed "s|^$2\$|$b|" "$O/sv_elab.f" > "$O/sv_plant.f"
	lint "$O/sv_plant.f" "$O/sv_plant.log" > /dev/null; drivers "$O/sv_plant.f" "$O/sv_plant.log"
	r=$(python3 -I "$O/sv_elab_judge.py" "$O/sv_plant.log" "$O/sv_cpu_nl.err" "$2" "$O/sv_plant.f") || true
	if echo "$r" | grep -qE "^FAIL $3 ($2|-):.*$4"; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; echo "$r" | head -5; f=1; fi
}
plant "the sound's upper bits without a driver" rtl/sv_top.sv UNDRIVEN audio_ '/assign \{audio_right\[5:4\]/d'
plant "a misspelt net" rtl/sv_top.sv IMPLICIT DIl 's/\.d_i +\(cpu_rwn \? DII/.d_i(cpu_rwn ? DIl/'
plant "a missing case" rtl/audio.sv LATCH CH1_dc "0,/2'b10: CH1_dc/{/2'b10: CH1_dc/d}"
plant "an address bus too narrow" Supervision.sv WIDTHEXPAND rom_addr 's/^wire \[18:0\] rom_addr;/wire [17:0] rom_addr;/'
plant "a register with two drivers" rtl/dma.sv MULTIDRIVEN lcd_div 's/^endmodule/always_ff @(negedge clk) lcd_div <= 0;\nendmodule/'
plant "the SDRAM's slot left open" Supervision.sv PINMISSING ref_slot '/\.ref_slot +\(ref_slot\)/d'
plant "a RAM's data left open" rtl/sv_top.sv PINMISSING data_a '/\.data_a\(DO\)/d'
plant "a net with two assigns" rtl/sv_top.sv DRIVER conflicting 's/^endmodule/assign audio_l = 16'"'"'d0;\nendmodule/' 
plant "a net used above its declaration" rtl/sv_top.sv USEDBEFORE phi1 's/^wire phi1 = (.*);/wire early = phi1;\nwire phi1 = \1;/'
if [ $f = 0 ]; then echo "PASSED: sv_elab --faults"; else echo "FAILED: sv_elab --faults"; exit 1; fi
