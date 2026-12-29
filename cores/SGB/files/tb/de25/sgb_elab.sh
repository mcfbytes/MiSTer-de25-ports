#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: the Verilog files and macros of SGB_DE25.qsf and its qips, the VHDL as GHDL's
# netlists (tb/de25/sgb_vhdl2v.sh), the HPS and the Altera IP as bench stand-ins. slang is the strict reader (order of
# declaration, procedural writes to nets), Verilator a second one: an error, or an implicit net, in either fails.
# usage: tb/de25/sgb_elab.sh   env: DE25_TB_OUT (default tb/out/de25); keeps $DE25_TB_OUT/v2v/nl.sv if it is there
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$T/elab"; T=$(cd "$T" && pwd); O=$T/elab
[ -s "$T/v2v/nl.sv" ] || sh tb/de25/sgb_vhdl2v.sh "$T/v2v"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# the shell's stand-ins, less its one-output core PLL; the core's two PLLs and GLOBAL
python3 -I - "$O" "$T" <<'PYEOF'
import re, sys
sys.path.insert(0, 'de25/tools')
import qfiles
O, T = sys.argv[1:]
s = open('tb/de25/de25_stubs.sv').read()
s, n = re.subn(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert n == 1
open(O + '/stubs.sv', 'w').write(s)
open(O + '/plls.sv', 'w').write('''module de25_pll_core(input wire refclk, rst, permit_cal, output wire outclk_0, outclk_1, outclk_2, locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}; assign locked = ~rst & permit_cal;
endmodule
module de25_pll_vid(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk}}; assign locked = ~rst;
endmodule
module GLOBAL(input wire in, output wire out); assign out = in; endmodule
''')
# ascal's netlist has its generics applied: the wrapper takes the names sys_top_de25 passes
a = re.sub(r'^module ascal\b', 'module ascal_nl', open(T + '/v2v/ascal_nl.v').read(), count=1, flags=re.M)
pl = re.findall(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', re.search(r'^module ascal_nl\s*\((.*?)\);', a, re.M | re.S).group(1))
open(O + '/ascal_wrap.sv', 'w').write(a + """
module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",
  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (%s);
ascal_nl u(%s);
endmodule
""" % (', '.join('%s wire %s %s' % x for x in pl), ', '.join('.%s(%s)' % (x[2], x[2]) for x in pl)))
q = open('SGB_DE25.qsf').read()
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', q, re.M)
fs = [e.value for e in qfiles.parse('SGB_DE25.qsf') if e.kind in ('VERILOG_FILE', 'SYSTEMVERILOG_FILE')]
sv = [f for f in fs if not f.endswith(('rtl/main.v', 'SGB.sv'))]
assert len(fs) - len(sv) == 2
# main.v is read as Verilog-2001 (a port named do): the readers get a copy with that one name escaped
# and VHDL port names match in any case: the copies take the netlist's spelling, so a name no port has stays wrong
nl = open(T + '/v2v/nl.sv').read()
ports = re.findall(r'\w+', re.search(r'^module\s+SNES\s*\((.*?)\);', nl, re.S | re.M).group(1))
spell = {w.lower(): w for w in ports}
m = open('rtl/main.v').read(); i = m.index('\nSNES SNES'); j = m.index(');', i)
inst = re.sub(r'\.(\w+)(\s*\()', lambda k: '.' + spell.get(k.group(1).lower(), k.group(1)) + k.group(2), m[i:j])
inst = re.sub(r'\.do\(', '.\\\\do (', inst)
open(O + '/main.v', 'w').write(m[:i] + inst + m[j:])
t = open('SGB.sv').read(); assert t.count('.q_A(') == 1
open(O + '/SGB.sv', 'w').write(t.replace('.q_A(', '.q_a('))
open(O + '/args', 'w').write('\n'.join('-D' + d for d in defs) + '\n')
open(O + '/files', 'w').write('\n'.join(['tb/de25/hps_subsys_bfm.sv', O + '/stubs.sv', O + '/plls.sv'] + sv + [O + '/main.v', O + '/SGB.sv', O + '/ascal_wrap.sv', T + '/v2v/nl.sv']) + '\n')
print('sgb_elab: %d Verilog files, %d macros' % (len(fs), len(defs)))
PYEOF
fail=0
if command -v slang >/dev/null; then
	# shellcheck disable=SC2046
	sl() { slang --std 1800-2017 --top de25_top --timescale 1ns/1ps -I . -I "$O" -I sys -I sys/de25 --error-limit 0 -Wno-everything \
		-DDE25_PIX_TX_PS=5555 "$@" $(cat "$O/args") $(cat "$O/files") 2>&1 || true; }
	# strict: use before declaration, in every file but sys/ and the five this core shares byte for byte with the
	# SNES port, which Quartus Prime Pro has built as they stand
	sl > "$O/slang_strict.log"
	own=$(grep ': error' "$O/slang_strict.log" | grep -vE '^(sys/.*|rtl/(hps_ext.v|cheatcodes.sv|chip/MSU1/(MSU.sv|msu_audio.v|msu_data_store.sv)).*) used before its declaration' || true)
	echo "slang, strict: $(grep -c ': error' "$O/slang_strict.log" || true) errors, $(echo "$own" | grep -c . || true) outside the files listed"
	[ -z "$own" ] || { fail=1; echo "$own" | head -20; }
	# and the whole design with that one rule off
	sl --allow-use-before-declare > "$O/slang.log"
	tail -n 1 "$O/slang.log"
	grep -q '^Build succeeded: 0 errors' "$O/slang.log" || { fail=1; grep ': error' "$O/slang.log" | head -20; }
else echo "slang: not run (not installed)"; fail=1; fi
sed -f tb/de25/sgb_video_v.sed rtl/chip/SGB/GB/video.v > "$O/video.v"
sed "s#^.*rtl/chip/SGB/GB/video.v#$O/video.v#" "$O/files" > "$O/files_v"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wno-fatal -Wno-lint -Wno-style -Wwarn-IMPLICIT -Wno-MULTIDRIVEN -I. -I"$O" -Isys -Isys/de25 \
	--top-module de25_top -DDE25_PIX_TX_PS=5555 $(cat "$O/args") $(cat "$O/files_v") > "$O/verilator.log" 2>&1 || true
n=$(grep -cE '^%Error|^%Warning-IMPLICIT' "$O/verilator.log" || true)
echo "verilator: $n errors or implicit nets"
[ "$n" = 0 ] || { fail=1; grep -E '^%Error|^%Warning-IMPLICIT' "$O/verilator.log" | head -20; }
[ $fail = 0 ] && echo "PASSED: sgb_elab" || { echo "FAILED: sgb_elab"; exit 1; }
