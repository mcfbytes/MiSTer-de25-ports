#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as TurboGrafx16_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL
# as GHDL netlists (tgfx_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit net, a missing pin or a port width mismatch at a module is a failure
#   slang       TurboGrafx16.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a
#               procedural assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
# usage: tb/de25/tgfx_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/tgfx_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/tgfx_vhdl.sh "$O"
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
e = qfiles.parse('TurboGrafx16_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL tgfx_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
print('tgfx_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -DTGFX_LINT -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/tgfx_stubs.sv $(cat "$O/files") "$O/pce_top.v" "$O/palette.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
core=$(grep -E '^%Warning' "$O/lint.log" | grep -E ': (TurboGrafx16\.sv|rtl/|de25/rtl/)' || true)
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's Verilog:"
echo "$core" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q 'hps_subsys_bfm\|%Warning' "$O/lint.log" || { echo "FAIL tgfx_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL tgfx_top verilator:"; echo "$bad" | head -30; fail=1; }
# slang: a parameter named above its declaration (CD_GET, CD_SET, ADDR_WIDTH, DATA_WIDTH) is one constant to Quartus
# Prime Pro (the released PSX and SNES ports carry the same text); anything else in the core's files is a failure
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") tb/de25/tgfx_stubs.sv $O/pce_top.v $O/palette.v" > "$O/$2" 2>&1 || true
}
sl "" slang_decl.log
bad=$(grep -E '^(TurboGrafx16\.sv|rtl/|de25/rtl/).*: ERROR' "$O/slang_decl.log" | grep -vE "'(CD_GET|CD_SET|ADDR_WIDTH|DATA_WIDTH)' used before" || true)
n=$(grep -c "used before its declaration" "$O/slang_decl.log" || true)
[ "$n" -gt 0 ] || { echo "FAIL tgfx_top: slang did not run"; tail -3 "$O/slang_decl.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL tgfx_top slang, declarations:"; echo "$bad" | head; fail=1; }
sl --allow-use-before-declare slang.log
grep -q 'ERROR' "$O/slang.log" && { echo "FAIL tgfx_top slang:"; grep -A2 ERROR "$O/slang.log" | head -20; fail=1; }
echo "slang: $(grep -c 'Warning' "$O/slang.log" || true) warnings, no name of the core's used before its declaration but four parameters"
[ $fail = 0 ] && echo "tgfx_top: PASS" || { echo "tgfx_top: FAIL"; exit 1; }
