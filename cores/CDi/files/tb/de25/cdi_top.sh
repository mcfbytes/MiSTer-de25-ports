#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as CDi_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as GHDL
# netlists (TG68K, the 6805, ascal with the build's generics), stand-ins for the HPS, the PLLs, the clock gate, the EMIF.
#   verilator   the whole design: any error, an implicit net, a missing pin or two drivers is a failure; width warnings
#               of the core's own files are counted
#   slang       CDi.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
# usage: tb/de25/cdi_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_top
mkdir -p "$O/ghdl"; O=$(cd "$O" && pwd)
# the core's VHDL in the build's order
V=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \.\.\/\([^ ]*\.vhd\) \].*/\1/p' de25/files_de25.qip)
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl"
# shellcheck disable=SC2086
ghdl -a $G $V
for u in tg68kdotc_verilog_wrapper ur6805; do
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog $u > "$O/$u.v" 2> "$O/$u.err" ||
		{ grep -A3 error "$O/$u.err"; echo "cdi_top: FAIL $u"; exit 1; }
done
# GHDL may write names in small letters; Verilog minds: the module and port names as the VHDL entities spell them
python3 -B -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
for net, vhd in (('tg68kdotc_verilog_wrapper', 'rtl/scc68070/tg68k/tg68dotc_verilog_wrapper.vhd'), ('ur6805', 'rtl/slave/6805.vhd')):
    v = open(vhd, errors='replace').read()
    m = re.search(r'(?is)\bentity\s+(%s)\s+is\s+port\s*\((.*?)\)\s*;\s*end\b' % net, v)
    if not m: sys.exit('FAIL cdi_top: no entity %s in %s' % (net, vhd))
    names = [m.group(1)] + [n.strip() for l in re.findall(r'(?m)^([\w ,]+):\s*(?:in|out)\b', m.group(2)) for n in l.split(',')]
    t = open('%s/%s.v' % (O, net)).read()
    a = re.search(r'(?im)^module\s+%s\b' % net, t)
    if not a: sys.exit('FAIL cdi_top: no module %s in its netlist' % net)
    b = t.index('endmodule', a.start())
    one = t[a.start():b]
    for n in names: one = re.sub(r'(?i)(?<![\w.\\])%s\b' % n, n, one)
    open('%s/%s.v' % (O, net), 'w').write(t[:a.start()] + one + t[b:])
PYEOF
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('CDi_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL cdi_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
open(O + '/shell', 'w').write('\n'.join(f for f in hdl if f not in core) + '\n')
# the core has simulation text under VERILATOR, which no build has: gone before the core's files are read
open(O + '/undef.v', 'w').write('`undef VERILATOR\n')
print('cdi_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys -Irtl/include --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/cdi_stubs.sv tb/de25/lp4b_emif_stub.sv $(cat "$O/shell") "$O/undef.v" $(cat "$O/core") "$O/tg68kdotc_verilog_wrapper.v" "$O/ur6805.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
python3 -B -I tb/de25/cdi_types_same.py || fail=1
python3 -B -I tb/de25/cdi_top_check.py verilator "$O/lint.log" || fail=1
# slang, one compilation unit a file as Quartus Prime Pro: a name used before its declaration is a failure
# yosys cannot take: a netlist name with a space behind it, $display with a string or an empty argument
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
O = sys.argv[1]
for u in ('tg68kdotc_verilog_wrapper', 'ur6805'):
    t = re.sub(r'\\(\S+)\s', lambda m: 'esc_' + re.sub(r'\W', '_', m[1]) + ' ', open('%s/%s.v' % (O, u)).read())
    open('%s/y_%s.v' % (O, u), 'w').write('`begin_keywords "1364-2005"\n' + t + '`end_keywords\n')
SHOW = re.compile(r'\$display\s*\((?:"(?:\\.|[^"\\])*"|[^()"]|\((?:[^()]|\([^()]*\))*\))*\)\s*;')
new = []
for f in open(O + '/core').read().split():
    os.makedirs(os.path.dirname('%s/y/%s' % (O, f)), exist_ok=True)
    open('%s/y/%s' % (O, f), 'w').write(SHOW.sub(';', open(f, errors='replace').read()))
    new.append('%s/y/%s' % (O, f))
open(O + '/ycore', 'w').write('\n'.join(new) + '\n')
PYEOF
sl() {   # FLAGS LIST-OF-CORE-FILES LOG AFTER
	yosys -m slang -p "read_slang $1 --std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") \
		-I$O -I. -Isys/de25 -Isys -Irtl/include $(grep -v 'de25/de25_top\.sv' "$O/shell" | tr '\n' ' ') $(tr '\n' ' ' < "$O/$2") \
		$O/fw_stubs.sv tb/de25/cdi_stubs.sv $O/y_tg68kdotc_verilog_wrapper.v $O/y_ur6805.v$4" > "$O/$3" 2>&1 || true
}
sl --ast-compilation-only core slang.log ""
python3 -B -I tb/de25/cdi_top_check.py slang "$O/slang.log" || fail=1
# emu's nets, VHDL included: undriven and multiply driven bits, logic loops. video_freak is framework text yosys refuses
sl "--keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare" ycore yosys.log "; hierarchy; proc; check"
python3 -B -I tb/de25/cdi_top_check.py check "$O/yosys.log" || fail=1
[ $fail = 0 ] && echo "cdi_top: PASS" || { echo "cdi_top: FAIL"; exit 1; }
