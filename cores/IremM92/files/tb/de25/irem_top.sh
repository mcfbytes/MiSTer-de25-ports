#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as <core>_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; ascal as a GHDL
# netlist; stand-ins for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a latch, a loop or a missing pin
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
#   yosys       emu with all it instantiates: a used bit without a driver, two drivers, a loop, a latch
# irem_top.allow: pins upstream leaves open. yosys reads V33 as a black box (its slang front end fails inside it)
# usage: tb/de25/irem_top.sh [F]   (F: planted faults, each of which must be found)
# needs GHDL, Verilator 5, yosys with slang; env: DE25_TB_OUT, FAULT (sed expression on the core's top)
set -eu
cd "$(dirname "$0")/../.."
REV=$(basename ./*_DE25.qsf .qsf); SV=Arcade-${REV%_DE25}.sv
if [ "${1:-}" = F ]; then
	bad=0; n=0; L=${DE25_TB_OUT:-tb/out/de25}/irem_top_f; mkdir -p "$L"
	while IFS='~' read -r name want expr; do
		n=$((n + 1))
		if FAULT=$expr DE25_TB_OUT=$L/$name sh tb/de25/irem_top.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif grep -qE "^  .*($want)" "$L/$name.log"; then echo "ok   fault $name: $(grep -m1 -E "^  .*($want)" "$L/$name.log" | cut -c1-150)"
		else echo "FAIL fault $name: failed, but without $want"; tail -5 "$L/$name.log"; bad=1; fi
	done <<'F'
late~used before|is used before|IMPLICIT~s/^assign VGA_F1 *= 0;/assign VGA_F1 = plant;\nwire plant = RESET;/
undriven~plant~s/^assign VGA_F1 *= 0;/wire plant;\nassign VGA_F1 = plant;/
doubled~AUDIO_S~s/^assign AUDIO_S *= 1;/&\nassign AUDIO_S = RESET;/
latch~latch ~s/^assign VGA_F1 *= 0;/reg plant; always @* if (RESET) plant = BUTTONS[0];\nassign VGA_F1 = plant;/
F
	[ $bad = 0 ] && echo "irem_top faults: PASS, $n found" || echo "irem_top faults: FAIL"
	exit $bad
fi
O=${DE25_TB_OUT:-tb/out/de25}/irem_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the sound CPU's VHDL as a netlist
VH=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \.\.\/\([^ ]*\) *\].*/\1/p' de25/files_de25.qip)
mkdir -p "$O/vhdl"
# shellcheck disable=SC2086
ghdl -a --std=08 -frelaxed --workdir="$O/vhdl" $(echo "$VH" | grep divider) $(echo "$VH" | grep -v divider) > "$O/vhdl.err" 2>&1 || { cat "$O/vhdl.err"; echo "FAIL irem_top: VHDL"; exit 1; }
ghdl --synth --std=08 -frelaxed --workdir="$O/vhdl" --out=verilog v30_core > "$O/cpu.v" 2> "$O/vhdl.err" || { grep error "$O/vhdl.err"; echo "FAIL irem_top: VHDL synthesis"; exit 1; }
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" "$REV" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse(sys.argv[2] + '.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL irem_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
if os.environ.get('FAULT'):
    f = 'Arcade-%s.sv' % sys.argv[2][:-5]
    old = open(f, newline='', encoding='latin-1').read().replace('\r', '')
    new = subprocess.run(['sed', os.environ['FAULT']], input=old, capture_output=True, text=True, check=True, encoding='latin-1').stdout
    if new == old: sys.exit('  FAIL irem_top: the fault changes nothing')
    open(O + '/' + f, 'w', encoding='latin-1').write(new)
    hdl = [O + '/' + f if x == f else x for x in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/inc', 'w').write(''.join('-I%s\n' % os.path.normpath('de25/' + d) for d in inc))
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('irem_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
INC="-I$O -I. -Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc")"
fail=0
# shellcheck disable=SC2046,SC2086
verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY -UVERILATOR \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" tb/de25/irem_stubs.sv \
	$(cat "$O/files") "$O/ascal.v" "$O/cpu.v" > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") tb/de25/irem_stubs.sv $O/cpu.v"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --allow-use-before-declare --blackboxed-module video_freak --blackboxed-module iir_filter_tap --blackboxed-module v30_core --blackboxed-module V33 $all; proc; check; dump -o $O/latch.dump t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
CORE="($SV|rtl/|de25/rtl/|[^ :]*/$SV)"
touch tb/de25/irem_top.allow
grep -q '%Warning' "$O/lint.log" || { echo "FAIL irem_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP|PINNOTFOUND)' "$O/lint.log" | grep -v 'MULTIDRIVEN.*sys/de25/de25_rst_sync' | grep -vFf tb/de25/irem_top.allow || true)
own=$(grep -E "^%Warning-(UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING): $CORE" "$O/lint.log" | grep -vFf tb/de25/irem_top.allow || true)
[ -z "$bad$own" ] || { printf 'FAIL irem_top verilator:\n'; printf '%s\n' "$bad" "$own" | grep . | sed 's/^/  /' | head -60; fail=1; }
grep -qE '^(Build|Top level design)' "$O/slang.log" || { echo "FAIL irem_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E 'ERROR:|error:' "$O/slang.log" | grep -vE '^sys/|compilation failed|Compilation failed|elaboration failed' || true)
[ -z "$bad" ] || { printf 'FAIL irem_top slang:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
grep -q 'Found and reported [0-9]* problems' "$O/check.log" || { echo "FAIL irem_top: yosys check did not run"; tail -5 "$O/check.log"; fail=1; }
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/check.log" | grep -vFf tb/de25/irem_top.allow || true)
lat=$(sed -n 's/^ *attribute \\src "\(.*\)"$/latch \1/p' "$O/latch.dump" 2>/dev/null | sort -u | grep -vFf tb/de25/irem_top.allow || true)
[ -z "$lat" ] || bad="$bad
$lat"
[ -z "$bad" ] || { printf 'FAIL irem_top yosys:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
[ $fail = 0 ] && echo "irem_top: PASS" || { echo "irem_top: FAIL"; exit 1; }
