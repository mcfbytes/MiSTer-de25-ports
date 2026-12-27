#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Apple-II_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists, tb/de25's stand-ins for the HPS, the PLLs and the clock gate. No simulation is run.
#   ghdl        T80s, hdd (with a VHDL stand-in for a5_tdp) and ssc_rom from de25/files_de25.qip
#   verilator   the whole design: an error, an implicit net, two drivers or a missing pin is a failure anywhere; in the core's
#               files also an undriven net, a latch, an open input and a width that does not fit (allowed ones: apple2_top.allow)
#   slang       emu read as IEEE 1800: a name used before its declaration is a failure
#   yosys       emu with the VHDL's netlists (video_freak, the framework's, as a black box): a net without a driver or with two, or a loop
# usage: tb/de25/apple2_top.sh [F]   F: planted faults, each of which must fail (needs GHDL, Verilator 5, yosys with slang)
# env:   DE25_TB_OUT (default tb/out/de25); FAULT "FILE|SED", an edit of a scratch copy of FILE (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "apple2_top: needs $t" >&2; exit 2; }; done
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/apple2_top_faults; mkdir -p "$L"; bad=0
	while IFS='~' read -r n w s; do
		if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/apple2_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "$w" "$L/$n.log"; then echo "ok   $n: found, $(grep -E "$w" "$L/$n.log" | head -1 | cut -c1-120)"
		else echo "FAIL $n: failed, but without $w"; tail -4 "$L/$n.log"; bad=1; fi
	done <<'EOF'
no_declaration~IMPLICIT.*led~Apple-II.sv|/^wire led;/d
late_use~FAIL EARLY Apple-II.sv led~Apple-II.sv|/^wire led;/d; $ i wire led;
no_driver~FAIL (UNDRIVEN|NODRIVER) rtl/apple2_top.v~rtl/apple2_top.v|s/\.IRQ_N\(mouse_4_irq_n\)/.IRQ_N()/
two_assigns~FAIL (DOUBLE|MULTIDRIVEN).*LED_USER~Apple-II.sv|s/^assign LED_USER .*/&\nassign LED_USER = CLK_50M;/
narrow_net~FAIL WIDTH.* Apple-II.sv ram_addr~Apple-II.sv|s/^wire \[17:0\] ram_addr;/wire [16:0] ram_addr;/
open_input~FAIL PINMISSING Apple-II.sv CLK_14M~Apple-II.sv|/^\t\.CLK_14M\(clk_sys\),/d
wrong_pin~PINNOTFOUND.*CLK_14X~Apple-II.sv|s/^\t\.CLK_14M\(clk_sys\),/\t.CLK_14X(clk_sys),/
lost_enable~FAIL PINMISSING rtl/woz/disk_ii_woz.sv CE~rtl/woz/disk_ii_woz.sv|s/^ *\.CE\(CE\),//
EOF
	[ $bad = 0 ] && echo "apple2_top faults: PASS" || { echo "apple2_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/apple2_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
F=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip | sed 's/^de25\/\.\.\///')
[ "$(echo "$F" | wc -l)" = 9 ] || { echo "FAIL apple2_top: not 9 VHDL files in de25/files_de25.qip"; exit 1; }
sh tb/de25/apple2_bench.sh a5_tdp_vhd "$O/a5_tdp.vhd"
netlist() {   # unit, files, generics
	rm -rf "$O/ghdl_$1" && mkdir -p "$O/ghdl_$1"
	# shellcheck disable=SC2086
	ghdl --synth --std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir="$O/ghdl_$1" --latches --out=verilog ${3:-} $2 -e "$1" \
		> "$O/$1.nl" 2> "$O/$1.err" && [ -s "$O/$1.nl" ] ||
		{ echo "FAIL apple2_top: ghdl $1"; grep -A3 'error' "$O/$1.err" | head -30; exit 1; }
	! grep -i 'latch' "$O/$1.err" || { echo "FAIL apple2_top: ghdl infers a latch in $1"; exit 1; }
}
netlist T80s "$(echo "$F" | grep /T80)" "-gMode=0 -gT2Write=1 -gIOWait=0"
netlist hdd "$O/a5_tdp.vhd $(echo "$F" | grep hdd)"
netlist ssc_rom "$(echo "$F" | grep ssc_rom)"
# GHDL may write a unit's and its ports' names in lower case: give each top back the VHDL file's spelling
python3 -B -I - "$O" $F <<'PYEOF'
import re, sys
O, files = sys.argv[1], sys.argv[2:]
src = '\n'.join(open(f, errors='replace').read() for f in files)
for unit in ('T80s', 'hdd', 'ssc_rom'):
    ent = re.search(r'(?is)^entity\s+%s\s+is(.*?)^end' % unit, src, re.M).group(1)
    ports = re.findall(r'(?im)^\s*(\w+)\s*:\s*(?:in|out)\b', re.sub(r'--.*', '', ent))
    t = open('%s/%s.nl' % (O, unit)).read()
    m = re.search(r'(?ims)^module\s+%s\b.*?^endmodule' % unit, t)
    if not m: sys.exit('FAIL apple2_top: no module %s in its netlist' % unit)
    b = re.sub(r'(?i)^module\s+\w+', 'module ' + unit + (' #(parameter Mode = 0, T2Write = 1, IOWait = 1)' if unit == 'T80s' else ''), m.group(0))
    for p in ports:
        b = re.sub(r'(?i)(?<![\w.\\])%s(?!\w)' % p, p, b)
    t = t[:m.start()] + b + t[m.end():]
    # GHDL 7's `\\a.b ` is the name yosys-slang makes when it flattens
    t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t)
    open('%s/%s.v05' % (O, unit), 'w').write(t)
    open('%s/%s_y.v' % (O, unit), 'w').write('`begin_keywords "1364-2005"\n' + t + '\n`end_keywords\n')
PYEOF
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# the framework's stand-ins, less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOS'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule
EOS
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Apple-II_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL apple2_top: missing %s' % missing)
if os.environ.get('FAULT'):
    import subprocess
    f, ed = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', '-E', ed, f], capture_output=True, text=True, check=True).stdout
    if new == open(f).read() or f not in hdl: sys.exit('FAIL apple2_top: the fault changes nothing')
    os.makedirs(O + '/fault', exist_ok=True)
    g = O + '/fault/' + os.path.basename(f)
    open(g, 'w').write(new)
    hdl = [g if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('apple2_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
INC="-I$O -I. -Isys/de25 -Isys -Irtl/mouse/jt6805"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v05 --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	"$O/pll_core.sv" $(cat "$O/files") "$O/T80s.v05" "$O/hdd.v05" "$O/ssc_rom.v05" "$O/ascal.v05" > "$O/lint.log" 2>&1 || true
fail=0
grep -q '^%Warning' "$O/lint.log" || { echo "FAIL apple2_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
[ -z "$bad" ] || { echo "FAIL apple2_top verilator:"; echo "$bad" | head -30; fail=1; }
yosys_run() { yosys -m slang -p "$1" 2>&1 || true; }
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv $O/pll_core.sv $O/T80s_y.v $O/hdd_y.v $O/ssc_rom_y.v"
yosys_run "read_slang --ast-compilation-only $SL" > "$O/slang.log"
yosys_run "read_slang --keep-hierarchy --blackboxed-module video_freak --allow-use-before-declare $SL; hierarchy; proc; check" > "$O/yosys.log"
python3 -B -I tb/de25/apple2_top_check.py "$O" || fail=1
[ $fail = 0 ] && echo "apple2_top: PASS" || { echo "apple2_top: FAIL"; exit 1; }
