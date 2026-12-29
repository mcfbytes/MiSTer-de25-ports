#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with the SMS core and the macros and files of SMS_DE25.qsf (VHDL as GHDL netlists, IP as stubs).
# Fails on any verilator error, implicit net or unknown pin; lists other warnings worth a look.
# usage: tb/de25/sms_lint.sh   env: DE25_TB_OUT; verilator and ghdl on PATH
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/sms_lint; mkdir -p "$O"
sh tb/de25/sms_ghdl.sh netlist "$O/core_nl.v" | tail -1
[ -s "$O/core_nl.v" ] || { echo "FAILED: sms_lint, no netlist"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# the framework's stubs without its one-output de25_pll_core; GHDL's `system` has the MAX_SPPL generic built in
python3 -I - "$O" <<'EOF'
import re, sys
O = sys.argv[1]
s = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert t != s
open(O + '/stubs.sv', 'w').write(t)
s = open('SMS.sv').read(); assert s.count('system #(.MAX_SPPL(63)) system') == 1
open(O + '/SMS.sv', 'w').write(s.replace('system #(.MAX_SPPL(63)) system', 'system system'))
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        p = 'de25/' + m.group(1)
        p = p.replace('de25/../', '')
        files.append(O + '/SMS.sv' if p == 'SMS.sv' else p)
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('SMS_DE25.qsf').read(), re.M)
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOF
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist; `priority` is a port name in vdp_background.vhd, a keyword to verilator
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
sed 's/\bpriority\b/priority_/g' "$O/core_nl.v" > "$O/core_nlp.v"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	-Wno-PINCONNECTEMPTY $(cat "$O/defs") -DDE25_PIX_TX_PS=5555 -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top \
	tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" tb/de25/sms_clk_models.sv $(cat "$O/files") "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/core_nlp.v" > "$O/lint.log" 2>&1 || true
echo "verilator -Wall: $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|PINNOTFOUND|MULTIDRIVEN|LATCH|BLKSEQ|SELRANGE|UNDRIVEN)' "$O/lint.log" \
	| grep -v 'core_nlp.v\|ascal_nl.v\|/stubs.sv\|hps_subsys_bfm\|: sys/' || :)
new=$(grep -E '^%Warning-WIDTH' "$O/lint.log" | grep -E 'de25/rtl/|SMS.sv' || :)
[ -z "$bad" ] || { echo "to look at:"; echo "$bad" | sed "s#$O/##" | sort | uniq | head -60; }
[ -z "$new" ] || { echo "widths:"; echo "$new" | sed "s#$O/##" | head -${SMS_LINT_W:-30}; }
if grep -q '^%Error' "$O/lint.log" || grep -E '^%Warning-(IMPLICIT|PINNOTFOUND)' "$O/lint.log" | grep -v '_nlp*.v\|: sys/\|/stubs.sv\|bfm' | grep -q .; then echo "FAILED: sms_lint"; exit 1; fi
echo "PASSED: sms_lint"
