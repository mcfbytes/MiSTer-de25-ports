#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as SCV_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate (tb/de25/de25_stubs.sv).
#   verilator   the whole design: any error, and an implicit or multiply driven net anywhere; in the core's own files also
#               an undriven net, a width mismatch, a latch, a loop and an open input
#   slang       emu read by yosys's slang front end as IEEE 1800: use before declaration, a procedural assignment to a
#               net, a missing import are errors, as in Quartus Prime Pro. Control: upstream's sound chip must fail
#   check       the netlist of emu: a used bit without a driver, a bit with two, a loop
# scv_top_check.py judges the logs and holds the allowances, each one file and one name. Five planted faults must be found.
# usage: tb/de25/scv_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT, DE25_TB_BASE (16e5bf7), DE25_TB_BASEDIR (see scv_lockstep.sh)
set -eu
cd "$(dirname "$0")/../.."
BASE=${DE25_TB_BASE:-16e5bf7}
O=${DE25_TB_OUT:-tb/out/de25}/scv_top; mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('SCV_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL scv_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('scv_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
INC="-I$O -I. -Irtl/scv/upd7800 -Isys/de25 -Isys"
fail=0
# elab NAME SED...: judges the design into $O/NAME.res; SED (FILE EXPRESSION) changes one file of it, for a planted fault
elab() {
	n=$1 F="$O/files"
	if [ $# -gt 1 ]; then
		rm -rf "$O/plant"; mkdir -p "$O/plant/$(dirname "$2")"
		sed "$3" "$2" > "$O/plant/$2"
		cmp -s "$2" "$O/plant/$2" && { echo "FAIL scv_top: the fault $n did not apply"; fail=1; }
		F="$O/files_plant"; sed "s#^$2\$#$O/plant/$2#" "$O/files" > "$F"
	fi
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv \
		$(cat "$F") "$O/ascal.v" > "$O/$n.lint.log" 2>&1 || true
	all="--std 1800-2017 --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") $INC $(tr '\n' ' ' < "$F") tb/de25/de25_stubs.sv"
	yosys -m slang -p "read_slang --ast-compilation-only $all" > "$O/$n.slang.log" 2>&1 || true
	# video_freak is a black box here: this front end takes no register written by both kinds of assignment
	yosys -m slang -p "read_slang --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak --keep-hierarchy $all; proc; check" \
		> "$O/$n.check.log" 2>&1 || true
	rc=0
	{ python3 -B -I tb/de25/scv_top_check.py verilator "$O/$n.lint.log" || rc=1
	python3 -B -I tb/de25/scv_top_check.py slang "$O/$n.slang.log" || rc=1
	python3 -B -I tb/de25/scv_top_check.py check "$O/$n.check.log" || rc=1; } > "$O/$n.res"
	return $rc
}
elab design || fail=1
cat "$O/design.res"
if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/rtl/scv/upd1771c/upd1771c.sv"
else git show "$BASE:rtl/scv/upd1771c/upd1771c.sv"; fi > "$O/upstream_upd1771c.sv"
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top upd1771c $O/upstream_upd1771c.sv" \
	> "$O/control.log" 2>&1 || true
grep -q 'before its declaration' "$O/control.log" && echo "ok   control: slang refuses upstream's upd1771c.sv" ||
	{ echo "FAIL scv_top: slang did not refuse the control"; tail -3 "$O/control.log"; fail=1; }
plant() {   # NAME MUST_BE_REPORTED FILE SED
	elab "$1" "$3" "$4" && { echo "FAIL scv_top: fault $1 passed"; fail=1; return; }
	grep -E "^FAIL scv_top $2" "$O/$1.res" > "$O/$1.hit" && echo "ok   fault $1: $(head -1 "$O/$1.hit" | cut -c14-150)" ||
		{ echo "FAIL scv_top: fault $1 not found"; cat "$O/$1.res"; fail=1; }
}
plant undriven 'check: Wire .*ioctl_wait.* no driver' scv.sv '/\.IOCTL_WAIT(ioctl_wait)/d'
plant open 'verilator: PINCONNECTEMPTY scv.sv.*ROMINIT_VALID' scv.sv 's/\.ROMINIT_VALID([^)]*)/.ROMINIT_VALID()/'
plant doubled 'check: multiple conflicting drivers.*LED_USER' scv.sv 's/^assign LED_USER = .*/&\nassign LED_USER = clk_sys;/'
plant narrow 'verilator: WIDTH.*rominit_addr' scv.sv 's/^wire \[16:0\]  rominit_addr;/wire [15:0]  rominit_addr;/'
plant late "slang: scv.sv: identifier 'aud_out' used before" scv.sv 's/^wire        clk_sys;/&\nwire [15:0] aud_early = aud_out;/'
[ $fail = 0 ] && echo "scv_top: PASS" || { echo "scv_top: FAIL"; exit 1; }
