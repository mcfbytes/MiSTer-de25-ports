#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as <core>_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; the core's VHDL and
# ascal as GHDL netlists; stand-ins for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a latch, a loop or a missing pin
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
# fx68k (Verilog, built by Quartus Prime Pro in other ports) is left out of the driver checks.
#   yosys       emu with all it instantiates, the VHDL netlist included: a used bit without a driver, two drivers, a loop, a latch
# usage: tb/de25/mcr_top.sh [F]   (F: planted faults, each of which must be found)
# needs GHDL, Verilator 5, yosys with slang; env: DE25_TB_OUT, FAULT (sed expression on the core's .sv)
set -eu
cd "$(dirname "$0")/../.."
REV=$(basename ./*_DE25.qsf .qsf); NAME=${REV%_DE25}; SV=Arcade-$NAME.sv; TOP=$(echo "$NAME" | tr '[:upper:]' '[:lower:]')
if [ "${1:-}" = F ]; then
	bad=0; n=0; L=${DE25_TB_OUT:-tb/out/de25}/mcr_top_f; mkdir -p "$L"
	while IFS='~' read -r name want expr; do
		n=$((n + 1))
		if FAULT=$expr DE25_TB_OUT=$L/$name sh tb/de25/mcr_top.sh > "$L/$name.log" 2>&1; then echo "FAIL fault $name: not found"; bad=1
		elif grep -qE "^  .*($want)" "$L/$name.log"; then echo "ok   fault $name: $(grep -m1 -E "^  .*($want)" "$L/$name.log" | cut -c1-150)"
		else echo "FAIL fault $name: failed, but without $want"; tail -5 "$L/$name.log"; bad=1; fi
	done <<'F'
late~used before|is used before|IMPLICIT~s/^assign VGA_F1 *= 0;/assign VGA_F1 = plant;\nwire plant = status[1];/
undriven~ioctl_wait~s/^wire        ioctl_wait = 1'b0;.*/wire        ioctl_wait;/
doubled~AUDIO_S~s/^assign AUDIO_S *= .*;/&\nassign AUDIO_S = clk_sys;/
undeclared~ioctl_wr~s/^wire  *ioctl_wr;//
latch~plant|LATCH~s/^assign VGA_F1 *= 0;/reg plant; always @* if (status[0]) plant = status[1];\nassign VGA_F1 = plant;/
F
	[ $bad = 0 ] && echo "mcr_top faults: PASS, $n found" || echo "mcr_top faults: FAIL"
	exit $bad
fi
O=${DE25_TB_OUT:-tb/out/de25}/mcr_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/mcr_vhdl.sh "$O" "$TOP" > "$O/vhdl.out" 2>&1 || { tail -20 "$O/vhdl.out"; echo "FAIL mcr_top: the VHDL"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" "$REV" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse(sys.argv[2] + '.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL mcr_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
if os.environ.get('FAULT'):
    import subprocess
    f = 'Arcade-%s.sv' % sys.argv[2][:-5]
    new = subprocess.run(['sed', os.environ['FAULT'], f], capture_output=True, text=True, check=True).stdout
    if new == open(f).read(): sys.exit('  FAIL mcr_top: the fault changes nothing')
    open(O + '/' + f, 'w').write(new)
    hdl = [O + '/' + f if x == f else x for x in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('mcr_top: %d Verilog files and the VHDL netlist; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
INC="-I$O -I. -Isys/de25 -Isys"; [ ! -d rtl/FX68K ] || INC="$INC -Irtl/FX68K"
fail=0
# the 68000's nanocode struct packed, for Verilator alone, which wants it so
cp "$O/files" "$O/files_v"
if [ -d rtl/FX68K ]; then
	sed 's/typedef struct {/typedef struct packed {/' rtl/FX68K/fx68k.sv > "$O/fx68k_v.sv"
	sed -i "s#^rtl/FX68K/fx68k.sv\$#$O/fx68k_v.sv#" "$O/files_v"
fi
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY -UVERILATOR \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" tb/de25/mcr_stubs.sv \
	$(cat "$O/files_v") "$O/$TOP.v" "$O/steer.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") tb/de25/mcr_stubs.sv $O/$TOP.v $O/steer.v"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --allow-use-before-declare --keep-hierarchy --blackboxed-module video_freak --blackboxed-module fx68k $all; proc; check; tee -o $O/latch.log select -list t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
CORE="($SV|rtl/|de25/rtl/|[^ :]*/$SV|[^ :]*/$TOP\.v)"
grep -q '%Warning' "$O/lint.log" || { echo "FAIL mcr_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP|PINNOTFOUND)' "$O/lint.log" | grep -vE 'MULTIDRIVEN.*(sys/de25/de25_rst_sync|fx68k_v\.sv)' || true)
own=$(grep -E "^%Warning-(UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING): $CORE" "$O/lint.log" | grep -vFf tb/de25/mcr_top.allow || true)
[ -z "$bad$own" ] || { printf 'FAIL mcr_top verilator:\n'; printf '%s\n' "$bad" "$own" | grep . | sed 's/^/  /' | head -30; fail=1; }
grep -qE '^(Build|Top level design)' "$O/slang.log" || { echo "FAIL mcr_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E 'ERROR:|error:' "$O/slang.log" | grep -vE '^sys/|compilation failed|Compilation failed|elaboration failed' || true)
[ -z "$bad" ] || { printf 'FAIL mcr_top slang:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
grep -q 'Found and reported [0-9]* problems' "$O/check.log" || { echo "FAIL mcr_top: yosys check did not run"; tail -5 "$O/check.log"; fail=1; }
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/check.log" | grep -vFf tb/de25/mcr_top.allow || true)
bad="$bad$(grep . "$O/latch.log" 2>/dev/null | grep -vFf tb/de25/mcr_top.allow | sed 's/^/latch /' || true)"
[ -z "$bad" ] || { printf 'FAIL mcr_top yosys:\n'; printf '%s\n' "$bad" | sed 's/^/  /' | head -30; fail=1; }
[ $fail = 0 ] && echo "mcr_top: PASS" || { echo "mcr_top: FAIL"; exit 1; }
