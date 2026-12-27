#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Amstrad_DE25.qsf builds it: its macros and file list (de25/tools/qfiles.py), the VHDL as GHDL
# netlists (ascal with the build's generics), the framework's stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: an error, an implicit net, two drivers, a missing module or an unknown pin fails anywhere;
#               in the core's own files every message but the unused ones fails, unless tb/de25/cpc_elab.allow has it with a reason
#   slang       emu with those netlists, read as IEEE 1800: a name used before its declaration fails
#   yosys       emu again: every undriven and every doubly driven bit, which Verilator 5 does not name
# usage: tb/de25/cpc_elab.sh [F|prep]   F: planted faults in Amstrad.sv, each of which must be named by its check. Nothing is simulated.
# Needs GHDL, Verilator 5, yosys with slang. env: DE25_TB_OUT (default tb/out/de25); FAULT, a sed script (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/cpc_elab_faults; mkdir -p "$L"; bad=0; n=0
	while IFS='|' read -r name want s; do
		n=$((n + 1))
		if FAULT=$s DE25_TB_OUT=$L/$name sh tb/de25/cpc_elab.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif grep -qE "^FAIL.*$want" "$L/$name.log"; then echo "ok   fault $name: $(grep -m1 -E "^FAIL.*$want" "$L/$name.log" | cut -c1-170)"
		else echo "FAIL fault $name: failed, but without $want"; grep FAIL "$L/$name.log" | head -5; bad=1; fi
	done < tb/de25/cpc_elab_faults.txt
	[ $bad = 0 ] && echo "PASSED: cpc_elab F, $n planted faults named" || { echo "FAILED: cpc_elab F"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/cpc_elab; mkdir -p "$O"; O=$(cd "$O" && pwd)
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "cpc_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
	-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err" || { echo "FAIL ghdl ascal"; tail -5 "$O/ascal.err"; exit 1; }
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
# the core's VHDL, each file in the qip's order, less the bytes that are not ASCII (they are in comments)
F=; mkdir -p "$O/s"
for f in $(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip); do
	LC_ALL=C tr -cd '\11\12\15\40-\176' < "$f" > "$O/s/$(basename "$f")"; F="$F $O/s/$(basename "$f")"
done
netlist() { # ENTITY [GENERICS]
	rm -rf "$O/g_$1"; mkdir -p "$O/g_$1"
	# shellcheck disable=SC2086
	ghdl --synth --std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide --latches --workdir="$O/g_$1" --out=verilog ${2:-} $F -e "$1" \
		> "$O/$1.v05" 2> "$O/$1.err" && [ -s "$O/$1.v05" ] || { echo "FAIL ghdl $1"; grep -A3 error "$O/$1.err" | head -20; exit 1; }
	echo "ghdl: $1, $(grep -c warning "$O/$1.err" || true) warnings"; grep warning "$O/$1.err" | sed 's/^.*\/s\//FAIL ghdl /' | sort | uniq -c > "$O/$1.warn" || true
}
netlist T80pa; netlist z80ctc_top; netlist CPC_Dandanator
netlist tzxplayer "-gNORMAL_PILOT_LEN=2000 -gNORMAL_SYNC1_LEN=855 -gNORMAL_SYNC2_LEN=855 -gNORMAL_ZERO_LEN=855 -gNORMAL_ONE_LEN=1710 -gHEADER_PILOT_PULSES=4095 -gNORMAL_PILOT_PULSES=4095"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Amstrad_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL cpc_elab: missing %s' % missing)
if os.environ.get('FAULT'):
    new = subprocess.run(['sed', os.environ['FAULT'], 'Amstrad.sv'], capture_output=True, text=True, check=True).stdout
    if new == open('Amstrad.sv').read(): sys.exit('FAIL cpc_elab: the fault changes nothing')
    open(O + '/Amstrad.sv', 'w').write(new)
    hdl = [O + '/Amstrad.sv' if f == 'Amstrad.sv' else f for f in hdl]
# Verilator defines VERILATOR, for which upstream's gate array has a second model; Quartus does not
ga = open('rtl/GA40010/ga40010.sv').read()
assert '`ifdef VERILATOR' in ga
open(O + '/ga40010.sv', 'w').write(ga.replace('`ifdef VERILATOR', '`ifdef CPC_NOT_DEFINED'))
hdl = [O + '/ga40010.sv' if f == 'rtl/GA40010/ga40010.sv' else f for f in hdl]
defs = [x.value for x in e if x.kind == 'VERILOG_MACRO']
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + d for d in defs) + '\n')
# the framework's stand-ins; its one-output de25_pll_core becomes this core's
t = open('tb/de25/de25_stubs.sv').read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
open(O + '/fw_stubs.sv', 'w').write(t)
open(O + '/pll_core.sv', 'w').write('''module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked = ~rst;
endmodule
''')
# GHDL writes names in lower case and VHDL has no case: a wrapper has each port as the instance spells it
w, names = '', {}
for ent, user in (('T80pa', 'rtl/Amstrad_motherboard.v'), ('tzxplayer', 'Amstrad.sv'), ('CPC_Dandanator', 'Amstrad.sv'), ('z80ctc_top', 'rtl/playcity/playcity.v')):
    nl = open(O + '/%s.v05' % ent).read()
    nl = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', nl)
    for m in re.findall(r'^module (\S+)', nl, re.M):
        if m in names: sys.exit('FAIL cpc_elab: module %s in two netlists' % m)
        names[m] = ent
    nl, n = re.subn(r'(?mi)^module %s\b' % ent, 'module %s_nl' % ent.lower(), nl)
    assert n == 1, ent
    open(O + '/%s.v05' % ent, 'w').write(nl)
    hdr = re.search(r'^module %s_nl\s*\((.*?)\);' % ent.lower(), nl, re.M | re.S).group(1)
    u = open(user, encoding='latin1').read().replace('\r', '')
    u = re.sub(r'//[^\n]*', '', u)
    u = re.sub(r'`ifndef MISTER_DE25\s.*?`endif', '', u, flags=re.S)
    u = re.sub(r'(`ifdef MISTER_DE25\b[^`]*)`else\b[^`]*`endif', r'\1', u)
    i = re.search(r'(?m)^%s\b' % ent, u).start()
    used = {x.lower(): x for x in re.findall(r'^\s*\.(\w+)\s*\(', u[i:re.search(r'\n\s*\);', u[i:]).end() + i], re.M)}
    gen = re.findall(r'^\s*\.([A-Z_0-9]+)\(\d+\)', u[i:u.index(')\n%s' % ent, i)], re.M) if ent == 'tzxplayer' else []
    for g in gen: used.pop(g.lower())
    p = [(d, r or '', used.pop(x.lower(), x), x) for d, r, x in re.findall(r'(input|output)\s+(?:wire\s+)?(\[[^]]+\])?\s*(\w+)', hdr)]
    if used: sys.exit('FAIL cpc_elab: %s has no port %s' % (ent, sorted(used.values())))
    w += 'module %s%s (\n%s\n);\n%s_nl nl(%s);\nendmodule\n' % (ent, ' #(parameter %s)' % ', '.join(g + ' = 0' for g in gen) if gen else '',
        ',\n'.join('  %s wire %s %s' % x[:3] for x in p), ent.lower(), ', '.join('.%s(%s)' % (x[3], x[2]) for x in p))
open(O + '/wrap.sv', 'w').write(w)
print('cpc_elab: %d Verilog files, macros %s' % (len(hdl), ' '.join(defs)))
PYEOF
[ "${1:-}" != prep ] || exit 0   # tb/de25/cpc_machine.sh takes the netlists, wrappers and lists from here
NL="$O/T80pa.v05 $O/tzxplayer.v05 $O/CPC_Dandanator.v05 $O/z80ctc_top.v05"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v05 --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" "$O/pll_core.sv" \
	$(cat "$O/files") "$O/wrap.sv" $NL "$O/ascal.v05" > "$O/lint.log" 2>&1 || true
{ echo '`begin_keywords "1364-2005"'; cat $NL; echo '`end_keywords'; } > "$O/vhdl_y.v"
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv $O/pll_core.sv $O/wrap.sv $O/vhdl_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || true
python3 -B -I tb/de25/cpc_elab.py "$O"
