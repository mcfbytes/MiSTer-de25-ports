#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Defender_DE25.qsf builds it (its macros and file list by de25/tools/qfiles.py; the core's VHDL and ascal
# as GHDL netlists; tb/de25/de25_stubs.sv for the HPS, the PLLs and the clock gate). Nothing is simulated.
#   verilator   the whole design: an error, an implicit or multiply driven net anywhere; in the core's files also an
#               undriven net, a latch, a loop, an open input or a width that does not fit
#   slang       emu as IEEE 1800: a name used above its declaration is an error, as Quartus Prime Pro may cut it
#   check       emu's netlist (yosys): a used bit without a driver, a bit with two, a loop
# defender_top.allow holds what is allowed, with the reasons. F: planted faults, each of which must be found.
# usage: tb/de25/defender_top.sh [F]   (GHDL, Verilator 5, yosys with slang on PATH)   env: DE25_TB_OUT, FAULT (FILE|SED)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	bad=0; n=0; L=${DE25_TB_OUT:-tb/out/de25}/defender_top_f; mkdir -p "$L"
	while IFS='~' read -r name w f; do
		n=$((n + 1))
		if FAULT=$f DE25_TB_OUT=$L/$name sh tb/de25/defender_top.sh > "$L/$name.log" 2>&1; then echo "FAIL $name: not found"; bad=1
		elif grep -qE "^FAIL .*$w" "$L/$name.log"; then echo "ok   $name: found"
		else echo "FAIL $name: failed, but without $w"; tail -3 "$L/$name.log"; bad=1; fi
	done <<'LIST'
late~def_state.* used before~Arcade-Defender.sv|/^wire       def_state;/d
undriven~ioctl_wait~Arcade-Defender.sv|s/^assign ioctl_wait = 0;/\/\/&/
doubled~AUDIO_S~Arcade-Defender.sv|s/^assign AUDIO_S = 0;/&\nassign AUDIO_S = clk_sys;/
open~(PINMISSING|PINCONNECTEMPTY).*extvbl~Arcade-Defender.sv|/^\t\.extvbl(extvbl1),/d
LIST
	[ $bad = 0 ] && echo "PASSED: defender_top faults, $n found" || { echo "FAILED: defender_top faults"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/defender_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/defender_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Defender_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL defender_top: missing %s' % missing)
if os.environ.get('FAULT'):
    f, s = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', s, f], capture_output=True, check=True).stdout
    if new == open(f, 'rb').read(): sys.exit('FAIL defender_top: the fault changes nothing')
    os.makedirs(O + '/plant/' + os.path.dirname(f), exist_ok=True)
    open(O + '/plant/' + f, 'wb').write(new)
    hdl = [O + '/plant/' + f if x == f else x for x in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('defender_top: %d Verilog files, macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/stubs.sv"      # the Template's, one output
INC="-DDFN_LINT -I$O -I. -Isys/de25 -Isys"
# shellcheck disable=SC2046,SC2086
verilator --lint-only +1364-2005ext+v --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" tb/de25/defender_pll.sv \
	$(cat "$O/files") "$O/defender.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
all="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$O/files") $O/stubs.sv tb/de25/defender_pll.sv $O/defender.v"
yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --allow-use-before-declare --keep-hierarchy $all; proc; check; tee -o $O/latch.log select -list t:\$dlatch* t:\$adlatch*" > "$O/check.log" 2>&1 || true
python3 -B -I tb/de25/defender_top.py "$O"
