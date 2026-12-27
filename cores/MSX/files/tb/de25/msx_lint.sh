#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of MSX_DE25.qsf: the files come from de25/de25.qip and de25/files_de25.qip,
# sys/ascal.vhd as tb/de25/top.sh builds it, the IP as stubs. Verilator first; then slang and yosys read `emu` again, because verilator
# is silent about a net used above its declaration and about two assigns on one net. An error, or an implicit, undriven or multiply
# driven net, latch, loop, cut width or open input in the core fails, less msx_lint.allow.
# usage: tb/de25/msx_lint.sh [--faults]   (then planted faults that must be reported)   env: DE25_TB_OUT; verilator, ghdl, yosys with slang on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "msx_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/msx_lint; mkdir -p "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
# the framework's stubs with a three-output de25_pll_core; the RAM block is msx_syncram.sv
s = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert t != s
open(O + '/stubs.sv', 'w').write(t + '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign outclk_2 = refclk; assign locked = ~rst;
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'MSX.sv' in files and 'de25/rtl/msx_ram_a5.sv' in files
files = ['tb/de25/hps_subsys_bfm.sv', O + '/stubs.sv', 'tb/de25/msx_syncram.sv'] + files + [O + '/ascal_wrap.sv', O + '/ascal_nl.v']
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('MSX_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: msx_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
cat > "$O/judge.py" <<'PYEOF'
import re, sys
bad = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'WIDTHTRUNC')
log, plant = sys.argv[1:3]
allow = []
for l in open('tb/de25/msx_lint.allow'):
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
files = [l.strip() for l in open(sys.argv[3]) if not l.startswith('-')]
n = fail = 0
seen = set()
for l in open(log, errors='replace'):
    m = re.match(r'%Yosys-(\w+): (\S+?):(\d+):(?:\d+:)? (.*)', l)
    if m:
        tag, f, ln, text = m.groups()
        if plant != '-' and '/plant/' in f: f = plant
        if f.startswith('sys/'): continue                    # the framework's own text
        text = re.sub(r' \[\d+\]', '', text).rstrip(': ')
        if (tag, f, text) in seen: continue                  # a line for each bit
        seen.add((tag, f, text))
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit: hit[0][-1] += 1; n += 1; continue
        fail += 1; print('FAIL %s %s:%s: %s' % (tag, f, ln, text[:300])); continue
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    kind, tag, f, ln, text = m.groups()
    real = f
    if plant != '-' and f and '/plant/' in f: f = plant   # a planted copy stands for its original
    core = f and (f.startswith('rtl/') or f.startswith('de25/rtl') or f == 'MSX.sv')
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
for a in allow:
    if not a[-1] and plant == '-': fail += 1; print('FAIL stale entry in msx_lint.allow: ' + '|'.join(a[:3]))
print('%s: msx_lint, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', n, fail))
sys.exit(1 if fail else 0)
PYEOF
lint() { # FILES LOG
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PINCONNECTEMPTY $(cat "$O/defs") -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top $(cat "$1") > "$2" 2>&1 || true
	[ -s "$2" ] || echo '%Error: verilator wrote nothing' > "$2"
}
# hps_io and video_freak (framework text) are boxes. yosys-slang shares one set of variables between the calls of a function without
# `automatic` and then reports conflicting drivers and loops: the second reading gets such functions as automatic ones
drivers() { # FILES LOG
	src=$(grep -E '^(sys/|rtl/|de25/rtl/|MSX\.sv|.*/plant/)' "$1" | grep -v '^sys/sys_top\|^sys/de25/' | tr '\n' ' ')
	o="$(cat "$O/defs") -I . -I $O -I sys -I sys/de25 --std 1800-2017 --unroll-limit 200000 --keep-hierarchy --top emu"
	o="$o --blackboxed-module hps_io --blackboxed-module video_freak $O/stubs.sv tb/de25/msx_syncram.sv sys/de25/de25_sdram_clk.sv"
	yosys -q -m slang -p "read_slang --error-limit 0 $o $src" 2>&1 | sed -n "s/^\([^ ]*\): ERROR: \(identifier .* used before its declaration.*\|cannot assign to a net.*\)/%Yosys-SLANG: \1: \2/p; s/^ERROR: \(too many errors.*\)/%Yosys-FAILED: -:0: \1/p" >> "$2"
	auto=; rm -rf "$O/auto"; mkdir "$O/auto"
	for x in $src; do
		if grep -qE '^\s*function ' "$x" && ! echo "$x" | grep -q '^sys/'; then
			y=$O/auto/$(echo "$x" | tr / _)
			sed -E '/^\s*function +automatic/!s/^(\s*)function /\1function automatic /' "$x" > "$y"; auto="$auto $y"
		else auto="$auto $x"; fi
	done
	yosys -q -m slang -p "read_slang --error-limit 0 --allow-use-before-declare $o $auto; proc; check; select -assert-any emu*; tee -q -o $2.flat flatten; tee -q -a $2.flat check" > "$2.y" 2>&1 ||
		echo "%Yosys-FAILED: -:0: $(grep -m1 ERROR "$2.y")" >> "$2"
	sed -n "s/^Warning: \(.*\(no driver\|conflicting drivers\|logic loop\).*\)/%Yosys-DRIVER: -:0: \1/p" "$2.y" | sort -u >> "$2"
}
lint "$O/files" "$O/lint.log"; drivers "$O/files" "$O/lint.log"
echo "verilator -Wall: $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors; $(wc -l < "$O/files") files"
python3 -I "$O/judge.py" "$O/lint.log" - "$O/files"
[ "${1:-}" = --faults ] || exit 0
mkdir -p "$O/plant"; f=0
plant() { # NAME FILE TAG TEXT SED: the edit must apply, and the message it must cause must come (yosys' DRIVER lines name no file)
	b="$O/plant/$(basename "$2")"; sed -E "$5" "$2" > "$b"
	if cmp -s "$b" "$2"; then echo "FAIL fault '$1': the edit matched nothing"; f=1; return; fi
	sed "s|^$2\$|$b|" "$O/files" > "$O/plant.files"
	lint "$O/plant.files" "$O/plant.log"; drivers "$O/plant.files" "$O/plant.log"
	r=$(python3 -I "$O/judge.py" "$O/plant.log" "$2" "$O/plant.files") || true
	if printf '%s\n' "$r" | grep -qE "^FAIL $3 ($2|-):.*$4"; then echo "ok   fault seen: $1"
	else echo "FAIL fault '$1': not seen"; printf '%s\n' "$r" | head -5; f=1; fi
}
plant "a misspelt net" MSX.sv IMPLICIT clk_sdram_pim 's/\.clk\(clk_sdram_pin\)/.clk(clk_sdram_pim)/'
plant "a net used above its declaration" rtl/msx_cpu.sv SLANG vdp_io 's/^wire vdp_io;/wire early = vdp_io2; wire vdp_io2 = 1; wire vdp_io;/'
plant "a net assigned in an always block" rtl/msx/devices/latch_port.sv SLANG 'cannot assign to a net' 's/output logic      \[7:0\] data_to_mapper/output            [7:0] data_to_mapper/'
plant "an undriven net" rtl/msx.sv DRIVER 'cpu_bus.m1 .*no driver' '/assign cpu_bus\.m1 /d'
plant "a net with two drivers" rtl/msx.sv DRIVER conflicting 's/^(assign cpu_bus\.m1 .*)$/\1 assign cpu_bus.m1 = 1;/'
plant "an input left open" rtl/msx.sv PINMISSING r800_sel '/\.r800_sel /d'
plant "an output cut by a narrow net" MSX.sv WIDTHEXPAND ddr3_dout 's/^wire       \[7:0\] ddr3_dout, ddr3_din;/wire [6:0] ddr3_dout; wire [7:0] ddr3_din;/'
if [ $f = 0 ]; then echo "PASSED: msx_lint --faults"; else echo "FAILED: msx_lint --faults"; exit 1; fi
