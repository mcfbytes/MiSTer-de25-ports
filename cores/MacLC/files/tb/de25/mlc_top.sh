#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as MacLC_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (mlc_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit or doubly driven net anywhere; in the core's files also an undriven
#               net, a width that does not fit, a latch, an open input
#   slang       emu as IEEE 1800: use before declaration, an assignment to a net, two drivers of a variable are errors
#   check       yosys: a used bit of emu, the VHDL included, without a driver or with two; loops, bit by bit
# mlc_top_check.py judges the logs and holds the allowances, each one file and one name.
# usage: tb/de25/mlc_top.sh [F]   F: also planted faults, each of which must be named (needs GHDL, Verilator, yosys with
#        slang)   env: DE25_TB_OUT (default tb/out/de25); MACROS, more macros ("MISTER_DE25_UART MACLC_DE25_ENET": the seams);
#        FAULT, "file|sed expression" for a scratch copy, and STAGE, the one judge of the four to run (the F arm sets both)
# F NAME...: those planted faults only, without the good file first
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	shift; ONLY=$*; [ -n "$ONLY" ] || sh tb/de25/mlc_top.sh || exit 1
	L=${DE25_TB_OUT:-tb/out/de25}/mlc_top_faults; mkdir -p "$L"
	cat > "$L/table" <<'EOF'
no_declaration~verilator~(IMPLICIT|Can't find).*clk_sdram~MacLC.sv|s/^wire clk_sys, clk_mem, clk_sdram;/wire clk_sys, clk_mem;/
no_driver~check~check.*sdram_do.*no driver~MacLC.sv|s/^	assign sdram_do = /	wire [15:0] nowhere = /
two_assigns~check~check.*conflicting.*sdram_do~MacLC.sv|s/^	assign sdram_do = .*/&  assign sdram_do = sdram_out;/
narrow_net~verilator~WIDTH.*v8_vga_r~MacLC.sv|s/^wire \[7:0\] v8_vga_r, /wire [6:0] v8_vga_r; wire [7:0] /
open_pin~verilator~PINMISSING.*clk_sd~MacLC.sv|/^		\.clk_sd  /d
wrong_pin~verilator~PINNOTFOUND.*flpAdr~MacLC.sv|s/^		\.flpAddr(flpAddr)/		.flpAdr(flpAddr)/
late_use~slang~slang.*disk_act.*before its declaration~MacLC.sv|/^reg disk_act;/d; s/^	integer disk_timeout = 0;/& reg disk_act;/
sub_no_driver~check~check.*sd_dqm.*no driver~rtl/sdram.v|s/^assign sd_dqm = .*//
latch~verilator~verilator.*LATCH.*hold~rtl/addrController_top.v|s/^	assign flpAddr = .*/	reg [22:0] hold; always @(*) if (dskReadAckInt) hold = dsk_int_sdram_word; assign flpAddr = hold;/
loop~loops~loops.*found logic loop~rtl/addrController_top.v|s/^	assign flpAddr = .*/	wire [22:0] ring = ring ^ dsk_int_sdram_word; assign flpAddr = ring;/
vhdl_latch~loops~loops.*exe_condition~rtl/tg68k/TG68KdotC_Kernel.vhd|/WHEN X"f" => exe_condition/d
EOF
	one() {
		if STAGE=$4 FAULT=$3 DE25_TB_OUT=$L/$1 sh tb/de25/mlc_top.sh > "$L/$1.log" 2>&1 < /dev/null; then echo "FAIL $1: not found"
		elif r=$(grep -m1 -E "^FAIL.*$2" "$L/$1.log"); then echo "ok   $1: $(printf '%s' "$r" | cut -c1-170)"
		else echo "FAIL $1: failed, but without $2"; tail -3 "$L/$1.log"; fi > "$L/$1.res"
	}
	n=0
	while IFS='~' read -r k g w s; do
		[ -z "$ONLY" ] || case " $ONLY " in *" $k "*) ;; *) continue;; esac
		n=$((n + 1)); N="${N:-} $k"; one "$k" "$w" "$s" "$g" &
		[ $((n % 6)) != 0 ] || wait
	done < "$L/table"
	wait
	k=0; for f in ${N:-}; do cat "$L/$f.res"; ! grep -q '^ok' "$L/$f.res" || k=$((k + 1)); done
	[ $n -gt 0 ] && [ $k = $n ] && echo "mlc_top F: PASS, $n faults named" || { echo "mlc_top F: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/mlc_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
rm -f "${O:?}"/*.log
sh tb/de25/mlc_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path[:0] = [os.path.abspath('de25/tools'), os.path.abspath('tb/de25')]
import mlc_boxes, qfiles
O = sys.argv[1]
e = qfiles.parse('MacLC_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL mlc_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO'] + [m + '=1' for m in os.environ.get('MACROS', '').split()]
rd = lambda f: open(f, newline='', encoding='latin1').read()
new = {}
def scratch(f, text, d='m'):                    # the same file name in a directory of its own; the judge drops that
    p = '%s/%s/%s' % (O, d, f)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, 'w', newline='', encoding='latin1').write(text)
    return p
new['MacLC.sv'] = scratch('MacLC.sv', mlc_boxes.no_pragma(rd('MacLC.sv')))
if os.environ.get('FAULT') and '.vhd|' not in os.environ['FAULT']:
    import subprocess
    f, x = os.environ['FAULT'].split('|', 1)
    t = subprocess.run(['sed', x, new.get(f, f)], capture_output=True, check=True).stdout.decode('latin1')
    if t == rd(new.get(f, f)): sys.exit('FAIL mlc_top: the fault changes nothing')
    new[f] = scratch(f, t)
f = 'rtl/dataController_top.sv'; t = rd(new.get(f, f))     # for the driver check only
if t.count(mlc_boxes.NBA[0]) != 1: sys.exit('FAIL mlc_top: no initial value of resetDelay')
scratch(f, t.replace(*mlc_boxes.NBA), 'y')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/files', 'w').write('\n'.join(new.get(f, f) for f in hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
open(O + '/boxes.sv', 'w').write(mlc_boxes.boxes())
print('mlc_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# GHDL's netlist is Verilog 2005: some of its names are SystemVerilog keywords; GHDL 7 writes \a.b for a__b
{ echo '`begin_keywords "1364-2005"'
  perl -pe 's/\\(\w+)\.(\w+)(?=\s)/$1__$2/g; s/^module TG68KdotC_Kernel\b/module TG68KdotC_Kernel_nl/i' "$O/mlcvhdl.v"
  echo '`end_keywords'; } > "$O/vhdl_nl.v"
python3 -B -I - "$O/vhdl_nl.v" <<'PYEOF'
import sys
sys.path.insert(0, 'tb/de25')
import mlc_boxes
t, n = mlc_boxes.full_cases(open(sys.argv[1]).read())
open(sys.argv[1], 'w').write(t)
print("mlc_top: %d cases of the VHDL netlist cover every code of their selector" % n)
PYEOF
INC="-I$O -I. -Irtl -Irtl/egret -Isys/de25 -Isys"
fail=0
is() { [ -z "${STAGE:-}" ] || [ "$STAGE" = "$1" ]; }
if is verilator; then
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" tb/de25/mlc_stubs.sv \
	"$O/boxes.sv" $(cat "$O/files") "$O/vhdl_nl.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
sed -i "s#$O/m/##g; s#$PWD/##g" "$O/lint.log"
python3 -B -I tb/de25/mlc_top_check.py verilator "$O/lint.log" || fail=1
fi
FL="$(tr '\n' ' ' < "$O/defs") $INC $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv tb/de25/mlc_stubs.sv $O/boxes.sv $O/vhdl_nl.v"
if is slang; then
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $FL" > "$O/slang.log" 2>&1 || true
sed -i "s#[^ ]*/m/\(rtl/\|de25/\|MacLC\)#\1#g; s#$PWD/##g" "$O/slang.log"
python3 -B -I tb/de25/mlc_top_check.py slang "$O/slang.log" || fail=1
fi
FY=$(printf '%s' "$FL" | sed "s#\($O/m/\)*rtl/dataController_top\.sv#$O/y/rtl/dataController_top.sv#")
# video_freak is a black box here: this front end takes no register written by both kinds of assignment
if is check || is loops; then
deep="; flatten; opt_clean; memory -nomap; techmap; opt_clean; tee -o $O/loops.log check"; [ "${STAGE:-}" != check ] || deep=
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak \
	--keep-hierarchy --error-limit 0 --top emu $FY; proc; tee -o $O/check.log check$deep" > "$O/yosys.log" 2>&1 || true
for l in check loops; do
	is $l || continue
	[ -s "$O/$l.log" ] || cp "$O/yosys.log" "$O/$l.log"; python3 -B -I tb/de25/mlc_top_check.py $l "$O/$l.log" || fail=1
done
fi
[ $fail = 0 ] && echo "mlc_top: PASS${MACROS:+ with $MACROS}" || { echo "mlc_top: FAIL"; exit 1; }
