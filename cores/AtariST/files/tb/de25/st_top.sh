#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as AtariST_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL
# as GHDL netlists (st_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit or doubly driven net anywhere; in the core's files also an undriven
#               net, a width that does not fit, a latch, a loop, an open input (it defines VERILATOR, slang does not)
#   slang       emu as IEEE 1800: use before declaration, an assignment to a net, two drivers of a variable are errors
#   check       yosys: a used bit of emu, the VHDL included, without a driver or with two; loops, bit by bit
# st_top_check.py judges the three logs and holds the allowances, each one file and one name.
# usage: tb/de25/st_top.sh [F]   F: also planted faults, each of which must be named (needs GHDL, Verilator, yosys with
#        slang)   env: DE25_TB_OUT (default tb/out/de25); FAULT, "file|sed expression" for a scratch copy (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	sh tb/de25/st_top.sh || exit 1
	L=${DE25_TB_OUT:-tb/out/de25}/st_top_faults; mkdir -p "$L"; bad=0; n=0
	while IFS='~' read -r k w s; do
		n=$((n + 1))
		if FAULT=$s DE25_TB_OUT=$L/$k sh tb/de25/st_top.sh > "$L/$k.log" 2>&1; then echo "FAIL $k: not found"; bad=1
		elif r=$(grep -m1 -E "^FAIL.*$w" "$L/$k.log"); then printf 'ok   %s: %.170s\n' "$k" "$r"
		else echo "FAIL $k: failed, but without $w"; tail -3 "$L/$k.log"; bad=1; fi
	done <<'EOF'
no_declaration~(IMPLICIT|Can't find).*clk_sdram~AtariST.sv|s/^wire clk_96, clk_32, clk_sdram;/wire clk_96, clk_32;/
no_driver~viking_cycle.*no driver~AtariST.sv|s/^assign viking_cycle = .*//
two_assigns~check.*conflicting.*mde60~AtariST.sv|s/^assign mde60 = status.30.;/&\nassign mde60 = 1'b0;/
narrow_net~WIDTH.*ram_data_out64~AtariST.sv|s/^wire .63:0. ram_data_out64;/wire [47:0] ram_data_out64;/
open_pin~PINMISSING.*clk_sd~AtariST.sv|/^	.clk_sd  /d
wrong_pin~PINNOTFOUND.*redy~AtariST.sv|s/^	.ready   /	.redy /
late_use~slang.*sdram_ready~AtariST.sv|/^wire sdram_ready;/d; s/^reg data_wr;/&\nwire sdram_ready;/
blitter_latch~loops.*logic loop.*~rtl/stBlitter.sv|/default:			next = DMAST_IDLE;/d
sub_no_driver~sd_dqm.*no driver~rtl/sdram.v|s/^assign sd_dqm = .*//
EOF
	[ $bad = 0 ] && echo "st_top faults: PASS, $n seen" || { echo "st_top faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/st_top
mkdir -p "$O"; O=$(cd "$O" && pwd); rm -f "$O"/*.log
sh tb/de25/st_vhdl.sh "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('AtariST_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL st_top: missing %s' % missing)
def scratch(f, text, d='m'):                # the same file name in a directory of its own; the judge drops that
    os.makedirs(os.path.dirname('%s/%s/%s' % (O, d, f)), exist_ok=True)
    open('%s/%s/%s' % (O, d, f), 'w', newline='').write(text)
    return '%s/%s/%s' % (O, d, f)
rd = lambda f: open(f, newline='', encoding='utf-8').read()
new = {}
# verilator defines VERILATOR and would read upstream's simulation-only halves, which Quartus never sees
for f in hdl:
    if f.startswith('rtl/') and '`ifdef VERILATOR' in rd(f): new[f] = scratch(f, rd(f).replace('`ifdef VERILATOR', '`ifdef NOT_IN_QUARTUS'))
# one unpacked structure is assigned in both ways, which verilator refuses; packed it has the same bits
f = 'rtl/fx68k/fx68k.sv'; t = rd(f); a = t.rindex('typedef struct {', 0, t.index('} s_nanod;'))
new[f] = scratch(f, t[:a] + 'typedef struct packed {' + t[a+16:])
if os.environ.get('FAULT'):
    import subprocess
    f, x = os.environ['FAULT'].split('|', 1)
    t = subprocess.run(['sed', x, new.get(f, f)], capture_output=True, check=True).stdout.decode()
    if t == rd(new.get(f, f)): sys.exit('FAIL st_top: the fault changes nothing')
    new[f] = scratch(f, t)
hdl = [new.get(f, f) for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
# for the driver check only: that front end takes no register with two asynchronous controls (both load the same value)
two = re.compile(r'always @\(posedge clk32, negedge (?:resb, negedge porb|porb, negedge (?:resb|ixdma))\)')
g = [f for f in hdl if f.endswith('rtl/gstmcu/gstmcu.v')][0]; t, n = two.subn('always @(posedge clk32)', rd(g))
if n != 3: sys.exit('FAIL st_top: %d registers with two asynchronous controls in gstmcu.v, 3 expected' % n)
scratch('rtl/gstmcu/gstmcu.v', t, 'y')
# nor a non-blocking assignment in an initial block: the simulation-only zeros of fx68k.sv's registers
g = [f for f in hdl if f.endswith('rtl/fx68k/fx68k.sv')][0]; t, n = re.subn(r"(regs68[LH]\[i\]) <= '0;", r"\1 = '0;", rd(g))
if n != 2: sys.exit('FAIL st_top: %d such assignments in fx68k.sv, 2 expected' % n)
t = t.replace('("microrom.mem"', '("rtl/fx68k/microrom.mem"').replace('("nanorom.mem"', '("rtl/fx68k/nanorom.mem"')   # Quartus looks beside the source
scratch('rtl/fx68k/fx68k.sv', t, 'y')
print('st_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# GHDL's netlists are Verilog 2005: some of their names are SystemVerilog keywords; GHDL 7 writes \a.b for a__b
{ echo '`begin_keywords "1364-2005"'; perl -pe 's/\\(\w+)\.(\w+)(?=\s)/$1__$2/g' "$O/stvhdl.v"; echo '`end_keywords'; } > "$O/vhdl_nl.v"
INC="-I$O -I. -Irtl/ikbd/hd63701 -Isys/de25 -Isys"
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") $INC --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/st_stubs.sv $(cat "$O/files") "$O/vhdl_nl.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
sed -i "s#$O/m/##g; s#$PWD/##g" "$O/lint.log"
python3 -B -I tb/de25/st_top_check.py verilator "$O/lint.log" || fail=1
FL="$(tr '\n' ' ' < "$O/defs") $INC $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv tb/de25/st_stubs.sv $O/vhdl_nl.v"
FY=$FL; for f in rtl/gstmcu/gstmcu.v rtl/fx68k/fx68k.sv; do FY=$(echo "$FY" | sed "s#\($O/m/\)*$f#$O/y/$f#"); done
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $FL" > "$O/slang.log" 2>&1 || true
sed -i "s#[^ ]*/m/\(rtl/\|AtariST\)#\1#g; s#$PWD/##g" "$O/slang.log"
python3 -B -I tb/de25/st_top_check.py slang "$O/slang.log" || fail=1
# video_freak is a black box here: this front end takes no register written by both kinds of assignment
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module video_freak \
	--keep-hierarchy --error-limit 0 --top emu $FY; proc; tee -o $O/check.log check; flatten; opt_clean; memory -nomap; techmap; opt_clean; \
	tee -o $O/loops.log check" > "$O/yosys.log" 2>&1 || true
for l in check loops; do [ -s "$O/$l.log" ] || cp "$O/yosys.log" "$O/$l.log"; python3 -B -I tb/de25/st_top_check.py $l "$O/$l.log" || fail=1; done
[ $fail = 0 ] && echo "st_top: PASS" || { echo "st_top: FAIL"; exit 1; }
