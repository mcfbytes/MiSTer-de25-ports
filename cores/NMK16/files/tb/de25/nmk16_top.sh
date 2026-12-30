#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as <core>_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; ascal as a GHDL
# netlist; stand-ins for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a latch, a loop or a missing pin
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
#   yosys       emu with all it instantiates: a used bit without a driver, two drivers, a loop, a latch
# nmk16_top.allow: what upstream leaves open or writes so (de25/NOTES.md)
# usage: tb/de25/nmk16_top.sh [NMK16_DE25|NMK16_Gunnail_DE25|NMK16_Macross2_DE25|NMK16_Raphero_DE25|F]   (F: planted faults, each of which must be found)
# needs GHDL, Verilator 5, yosys with slang; env: DE25_TB_OUT, FAULT (sed expression on the core's top)
set -eu
cd "$(dirname "$0")/../.."
[ "${1:-}" = F ] || { REV=${1:-NMK16_DE25}; Q=de25/files_de25$(echo "$REV" | tr A-Z a-z | sed "s/^nmk16//; s/_de25$//").qip
SV=$(grep -o "NMK16_[A-Za-z0-9]*\.sv" "$Q"); }
if [ "${1:-}" = F ]; then REV=NMK16_DE25; SV=NMK16_Afega.sv
	bad=0; n=0; L=${DE25_TB_OUT:-tb/out/de25}/nmk16_top_f; mkdir -p "$L"
	while IFS='~' read -r name want expr; do
		n=$((n + 1))
		if FAULT=$expr DE25_TB_OUT=$L/$name sh tb/de25/nmk16_top.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif grep -qE "^  .*($want)" "$L/$name.log"; then echo "ok   fault $name: $(grep -m1 -E "^  .*($want)" "$L/$name.log" | cut -c1-150)"
		else echo "FAIL fault $name: failed, but without $want"; tail -5 "$L/$name.log"; bad=1; fi
	done <<'F'
late~used before|is used before|IMPLICIT~s/^assign VGA_F1 *= 0;/assign VGA_F1 = plant;\nwire plant = RESET;/
undriven~plant~s/^assign VGA_F1 *= 0;/wire plant;\nassign VGA_F1 = plant;/
doubled~AUDIO_S~s/^assign AUDIO_S *= 1;/&\nassign AUDIO_S = RESET;/
latch~latch ~s/^assign VGA_F1 *= 0;/reg plant; always @* if (RESET) plant = BUTTONS[0];\nassign VGA_F1 = plant;/
F
	[ $bad = 0 ] && echo "nmk16_top faults: PASS, $n found" || echo "nmk16_top faults: FAIL"
	exit $bad
fi
O=${DE25_TB_OUT:-tb/out/de25}/nmk16_top_$REV; mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
sed '/^module de25_pll_core/,/^endmodule/d; /^module de25_clkgate/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" "$REV" "$Q" "$SV" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse(sys.argv[2] + '.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL nmk16_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open(sys.argv[3]).read(), re.M)
if os.environ.get('FAULT'):
    f = sys.argv[4]
    old = open(f, newline='', encoding='latin-1').read().replace('\r', '')
    new = subprocess.run(['sed', os.environ['FAULT']], input=old, capture_output=True, text=True, check=True, encoding='latin-1').stdout
    if new == old: sys.exit('  FAIL nmk16_top: the fault changes nothing')
    open(O + '/' + f, 'w', encoding='latin-1').write(new)
    hdl = [O + '/' + f if x == f else x for x in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/inc', 'w').write(''.join('-I%s\n' % os.path.normpath('de25/' + d) for d in inc))
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('nmk16_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
INC="-I$O -I. -Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc")"
fail=0
# shellcheck disable=SC2046,SC2086
# fx68k drives single members of a struct by both kinds of assignment, no member by both (upstream's own text)
printf '`verilator_config\nlint_off -rule BLKANDNBLK -file "*/fx68k.sv"\n' > "$O/fx68k.vlt"
verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY -UVERILATOR \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" tb/de25/nmk16_stubs.sv "$O/fx68k.vlt" \
	$(cat "$O/files") "$O/ascal.v" > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") tb/de25/nmk16_stubs.sv"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --allow-use-before-declare --ignore-initial --blackboxed-module video_freak --blackboxed-module iir_filter_tap $all; proc; check; dump -o $O/latch.dump t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
CORE="($SV|rtl/|de25/rtl/|[^ :]*/$SV)"
touch tb/de25/nmk16_top.allow
grep -q '%Warning' "$O/lint.log" || { echo "FAIL nmk16_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP|PINNOTFOUND)' "$O/lint.log" | grep -v 'MULTIDRIVEN.*sys/de25/de25_rst_sync' | grep -vFf tb/de25/nmk16_top.allow || true)
own=$(grep -E "^%Warning-(UNDRIVEN|LATCH|UNOPTFLAT): $CORE" "$O/lint.log" | grep -vFf tb/de25/nmk16_top.allow || true)
# a missing pin counts when it is an input of the core's own module, or one of hps_io's that this core uses
python3 -B -I tb/de25/nmk16_pins.py "$O/lint.log" "$O/files" "$SV" > "$O/pins" || { echo "FAIL nmk16_top: the missing pins"; fail=1; }
own="$own$(cat "$O/pins")"
[ -z "$bad$own" ] || { printf 'FAIL nmk16_top verilator:\n'; printf '%s\n' "$bad" "$own" | grep . | sed 's/^/  /' | head -60; fail=1; }
grep -qE '^(Build|Top level design)' "$O/slang.log" || { echo "FAIL nmk16_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E 'ERROR:|error:' "$O/slang.log" | grep -vE '^sys/|^[^ ]*/(tg68|t80)[.]v|compilation failed|Compilation failed|elaboration failed' || true)
[ -z "$bad" ] || { printf 'FAIL nmk16_top slang:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
# fx68kAlu's row decoder: a variable of a case statement, which yosys takes for a loop (upstream's text, no register in it)
python3 -I - "$O/check.log" <<'PY'
import re, sys
t = open(sys.argv[1], errors='replace').read()
open(sys.argv[1], 'w').write(re.sub(r'Warning: found logic loop in module emu:\n((?:[ \t]+.*\n)+)', lambda m: '' if 'alu.rowDecoder.$' in m.group(1) else m.group(0), t))
PY
grep -q 'Found and reported [0-9]* problems' "$O/check.log" || { echo "FAIL nmk16_top: yosys check did not run"; tail -5 "$O/check.log"; fail=1; }
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/check.log" | grep -vFf tb/de25/nmk16_top.allow || true)
lat=$(sed -n 's/^ *attribute \\src "\(.*\)"$/latch \1/p' "$O/latch.dump" 2>/dev/null | sort -u | grep -vFf tb/de25/nmk16_top.allow || true)
[ -z "$lat" ] || bad="$bad
$lat"
[ -z "$bad" ] || { printf 'FAIL nmk16_top yosys:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
[ $fail = 0 ] && echo "nmk16_top: PASS" || { echo "nmk16_top: FAIL"; exit 1; }
