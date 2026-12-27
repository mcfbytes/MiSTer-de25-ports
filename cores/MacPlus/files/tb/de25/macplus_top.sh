#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as MacPlus_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (macplus_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit or doubly driven net anywhere; in the core's files also an undriven
#               net, a width that does not fit, a latch, an open input
#   slang       emu as IEEE 1800: use before declaration, an assignment to a net, two drivers of a variable are errors
#   check       yosys: a used bit of emu, the VHDL included, without a driver or with two; loops, bit by bit
# macplus_top_check.py judges the logs and holds the allowances, each one file and one name.
# usage: tb/de25/macplus_top.sh [F]   F: also planted faults, each of which must be named (needs GHDL, Verilator, yosys with
#        slang)   env: DE25_TB_OUT (default tb/out/de25); FAULT, "file|sed expression" for a scratch copy (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	sh tb/de25/macplus_top.sh || exit 1
	L=${DE25_TB_OUT:-tb/out/de25}/macplus_top_faults; mkdir -p "$L"; bad=0; n=0
	while IFS='~' read -r k w s; do
		n=$((n + 1))
		if FAULT=$s DE25_TB_OUT=$L/$k sh tb/de25/macplus_top.sh > "$L/$k.log" 2>&1; then echo "FAIL $k: not found"; bad=1
		elif r=$(grep -m1 -E "^FAIL.*$w" "$L/$k.log"); then echo "ok   $k: $(echo "$r" | cut -c1-170)"
		else echo "FAIL $k: failed, but without $w"; tail -3 "$L/$k.log"; bad=1; fi
	done <<'EOF'
no_declaration~(IMPLICIT|Can't find).*clk_sdram~MacPlus.sv|s/^wire clk_sdram, pll_lock_a/wire pll_lock_a/
no_driver~check.*pram_hold.*no driver~MacPlus.sv|s/^assign pram_hold = /wire nowhere = /
two_assigns~check.*conflicting.*serialCTS~MacPlus.sv|s/^assign serialCTS = 1'b0;/&  assign serialCTS = clk8;/
narrow_net~WIDTH.*ioctl_data~MacPlus.sv|s/^wire \[15:0\] ioctl_data;/wire [14:0] ioctl_data;/
open_pin~PINMISSING.*clk_sd~MacPlus.sv|/^	\.clk_sd  /d
wrong_pin~PINNOTFOUND.*redy~MacPlus.sv|s/^	\.ready   /	.redy /
late_use~slang.*keyData.*before its declaration~rtl/adb.sv|0,/^reg \[7:0\] keyData;/{/^reg \[7:0\] keyData;/d}; s/`ifndef MISTER_DE25/`ifndef NEVER/
sub_no_driver~check.*sd_dqm.*no driver~de25/rtl/sdram_a5.sv|s/^assign sd_dqm = .*//
latch~verilator.*LATCH.*hold~rtl/dataController_top.sv|s/^	assign diskEject = .*/	reg [1:0] hold; always @(*) if (seFDHD) hold = fdhdEject; assign diskEject = hold;/
loop~loops.*found logic loop~rtl/dataController_top.sv|s/^	assign diskEject = .*/	wire [1:0] ring = ring ^ fdhdEject; assign diskEject = ring;/
vhdl_latch~loops.*exe_condition~rtl/tg68k/TG68KdotC_Kernel.vhd|/WHEN X"f" => exe_condition/d
EOF
	[ $bad = 0 ] && echo "macplus_top F: PASS, $n faults named" || { echo "macplus_top F: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/macplus_top
mkdir -p "$O"; O=$(cd "$O" && pwd); rm -f "$O"/*.log
DE25_TB_OUT=$O sh tb/de25/macplus_vhdl.sh
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path[:0] = [os.path.abspath('de25/tools'), os.path.abspath('tb/de25')]
import macplus_boxes, qfiles
O = sys.argv[1]
e = qfiles.parse('MacPlus_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL macplus_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
rd = lambda f: open(f, newline='', encoding='latin1').read()
def scratch(f, text, d='m'):                # the same file name in a directory of its own; the judge drops that
    os.makedirs(os.path.dirname('%s/%s/%s' % (O, d, f)), exist_ok=True)
    open('%s/%s/%s' % (O, d, f), 'w', newline='', encoding='latin1').write(text)
    return '%s/%s/%s' % (O, d, f)
new = {}
# one unpacked structure is assigned in both ways, which verilator refuses; packed it has the same bits
f = 'rtl/fx68k/fx68k.sv'; t = rd(f); a = t.rindex('typedef struct {', 0, t.index('} s_nanod;'))
new[f] = scratch(f, t[:a] + 'typedef struct packed {' + t[a+16:])
if os.environ.get('FAULT') and '.vhd|' not in os.environ['FAULT']:
    import subprocess
    f, x = os.environ['FAULT'].split('|', 1)
    t = subprocess.run(['sed', x, new.get(f, f)], capture_output=True, check=True).stdout.decode('latin1')
    if t == rd(new.get(f, f)): sys.exit('FAIL macplus_top: the fault changes nothing')
    new[f] = scratch(f, t)
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
hdl = [new.get(f, f) for f in hdl]
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
# for the driver check only: that front end takes no non-blocking assignment in an initial block (zeros for simulation)
g = new['rtl/fx68k/fx68k.sv']; t, n = re.subn(r"(regs68[LH]\[i\]) <= '0;", r"\1 = '0;", rd(g))
if n != 2: sys.exit('FAIL macplus_top: %d such assignments in fx68k.sv, 2 expected' % n)
t = t.replace('("microrom.mem"', '("rtl/fx68k/microrom.mem"').replace('("nanorom.mem"', '("rtl/fx68k/nanorom.mem"')
scratch('rtl/fx68k/fx68k.sv', t, 'y')
f = 'rtl/dataController_top.sv'; t = rd(new.get(f, f)); u = t.replace("resetDelay <= 20'hFFFFF;", "resetDelay = 20'hFFFFF;", 1)
if t == u: sys.exit('FAIL macplus_top: no initial value of resetDelay')
scratch(f, u, 'y')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('macplus_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
boxes = '''// written by tb/de25/macplus_top.sh
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk & ~rst}};
assign locked = ~rst & permit_cal;
endmodule
'''
boxes += macplus_boxes.boxes()
open(O + '/boxes.sv', 'w').write(boxes)
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# GHDL's netlists are Verilog 2005: some of their names are SystemVerilog keywords; GHDL 7 writes \a.b for a__b
{ echo '`begin_keywords "1364-2005"'
  for e in via6522 TG68KdotC_Kernel; do
	perl -pe 's/\\(\w+)\.(\w+)(?=\s)/$1__$2/g; s/^module '$e'\b/module '$e'_nl/i' "$O/macplus_vhdl/$e.v"; done
  echo '`end_keywords'; } > "$O/vhdl_nl.v"
[ "$(grep -c '^module .*_nl$' "$O/vhdl_nl.v")" = 2 ] || { echo "FAIL macplus_top: not two netlists"; grep '^module' "$O/vhdl_nl.v"; exit 1; }
python3 -B -I - "$O/vhdl_nl.v" <<'PYEOF'
import sys
sys.path.insert(0, 'tb/de25')
import macplus_boxes
t, n = macplus_boxes.full_cases(open(sys.argv[1]).read())
open(sys.argv[1], 'w').write(t)
print("macplus_top: %d cases of the VHDL netlists cover every code of their selector" % n)
PYEOF
INC="-I$O -I. -Irtl -Isys/de25 -Isys"
fail=0
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	"$O/boxes.sv" $(cat "$O/files") "$O/vhdl_nl.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
sed -i "s#$O/m/##g; s#$PWD/##g" "$O/lint.log"
python3 -B -I tb/de25/macplus_top_check.py verilator "$O/lint.log" || fail=1
FL="$(tr '\n' ' ' < "$O/defs") $INC $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv $O/boxes.sv $O/vhdl_nl.v"
FY=$FL; for f in rtl/fx68k/fx68k.sv rtl/dataController_top.sv; do FY=$(echo "$FY" | sed "s#\($O/m/\)*$f#$O/y/$f#"); done
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $FL" > "$O/slang.log" 2>&1 || true
sed -i "s#[^ ]*/m/\(rtl/\|de25/\|MacPlus\)#\1#g; s#$PWD/##g" "$O/slang.log"
python3 -B -I tb/de25/macplus_top_check.py slang "$O/slang.log" || fail=1
# video_freak is a black box here: this front end takes no register written by both kinds of assignment
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak \
	--keep-hierarchy --error-limit 0 --top emu $FY; proc; tee -o $O/check.log check; flatten; opt_clean; memory -nomap; techmap; opt_clean; \
	tee -o $O/loops.log check" > "$O/yosys.log" 2>&1 || true
for l in check loops; do [ -s "$O/$l.log" ] || cp "$O/yosys.log" "$O/$l.log"; python3 -B -I tb/de25/macplus_top_check.py $l "$O/$l.log" || fail=1; done
[ $fail = 0 ] && echo "macplus_top: PASS" || { echo "macplus_top: FAIL"; exit 1; }
