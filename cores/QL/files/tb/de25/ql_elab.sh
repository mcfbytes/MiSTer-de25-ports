#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as QL_DE25.qsf builds it: its macros and file list (de25/tools/qfiles.py), the 8049 and ascal as GHDL's
# netlists, stand-ins for the HPS, the PLLs and altera_syncram. It needs the framework's sys/sd_card.sv for this board (C21).
#   verilator   the whole design: any error, an implicit or doubly driven net anywhere; in the core's files also an undriven
#               net, a width that does not fit, a latch, an incomplete case, an open pin
#   slang       emu as IEEE 1800: a name used before its declaration, an assignment to a net, two drivers of a variable
#   check       yosys: a bit of emu, the 8049 included, without a driver or with two; `loops` looks again bit by bit, flattened
# ql_elab_check.py judges the four logs with tb/de25/ql_elab.allow, one file and one name a line. Nothing is simulated.
# usage: tb/de25/ql_elab.sh [F]   F: also planted faults, each of which must be named. Needs GHDL, Verilator 5, yosys with slang
# env: DE25_TB_OUT (default tb/out/de25); FAULT, "file|sed expression" for a scratch copy (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	sh tb/de25/ql_elab.sh || exit 1
	L=${DE25_TB_OUT:-tb/out/de25}/ql_elab_faults; mkdir -p "$L"; bad=0; n=0
	while IFS='~' read -r k w s; do
		n=$((n + 1))
		if FAULT=$s DE25_TB_OUT=$L/$k sh tb/de25/ql_elab.sh > "$L/$k.log" 2>&1; then echo "FAIL $k: not found"; bad=1
		elif r=$(grep -m1 -E "^FAIL.*$w" "$L/$k.log"); then printf 'ok   %s: %.150s\n' "$k" "$r"
		else echo "FAIL $k: failed, but without $w"; tail -3 "$L/$k.log"; bad=1; fi
	done <<'EOL'
no_declaration~slang.*sdram_ready~QL.sv|/^wire sdram_ready;/d
late_use~slang.*early irq_pending~rtl/zx8302.v|/^wire \[7:0\] irq_pending;/d; s/^assign irq_pending = /wire [7:0] irq_pending = /
no_driver~zx8302_sel.*no driver~QL.sv|s/^wire zx8302_sel = .*/wire zx8302_sel;/
two_assigns~check.*conflicting.*cpu_as~QL.sv|s/^assign cpu_as = !cpu_as_n;/&\nassign cpu_as = cpu_rw;/
narrow_net~WIDTH.*sd_buff_dout~QL.sv|s/^wire \[15:0\] sd_buff_dout;/wire [7:0] sd_buff_dout;/
open_pin~PINMISSING.* vs:~QL.sv|/^	\.vs           (/d
wrong_pin~PINNOTFOUND.*redy~QL.sv|s/^	\.ready	/	.redy	/
sub_no_driver~SDRAM_nRAS.*no driver~rtl/sdram.sv|s/^assign SDRAM_nRAS = .*//
open_8049_pin~PINMISSING.*xtal_en_i~rtl/ipc.v|/\.xtal_en_i/d
EOL
	[ $bad = 0 ] && echo "PASSED: ql_elab faults, $n seen" || { echo "FAILED: ql_elab faults"; exit 1; }
	exit 0
fi
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "ql_elab.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/ql_elab
mkdir -p "$O"; O=$(cd "$O" && pwd); rm -f "${O:?}"/*.log
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
sh tb/de25/ql_ghdl.sh "$O/t8049.v"
python3 -B -I - "$O" <<'PYEOF'
import os, re, subprocess, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('QL_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL ql_elab: missing %s' % missing)
rd = lambda f: open(f, newline='', encoding='latin1').read()
def once(text, pat, to, n=1):
    text, k = re.subn(pat, to, text, flags=re.S | re.M)
    if k != n: sys.exit('FAIL ql_elab: %d matches, not %d, for %s' % (k, n, pat))
    return text
def scratch(f, text, d='m'):                # the same file name in a directory of its own; the judge drops that
    os.makedirs(os.path.dirname('%s/%s/%s' % (O, d, f)), exist_ok=True)
    open('%s/%s/%s' % (O, d, f), 'w', newline='', encoding='latin1').write(text)
    return '%s/%s/%s' % (O, d, f)
new = {}
# one unpacked structure is assigned in both ways, which verilator refuses; packed it has the same bits
f = 'rtl/fx68k/fx68k.sv'; t = rd(f); a = t.rindex('typedef struct {', 0, t.index('} s_nanod;'))
new[f] = scratch(f, t[:a] + 'typedef struct packed {' + t[a+16:])
if os.environ.get('FAULT'):
    f, x = os.environ['FAULT'].split('|', 1)
    t = subprocess.run(['sed', x, new.get(f, f)], capture_output=True, check=True).stdout.decode('latin1')
    if t == rd(new.get(f, f)): sys.exit('FAIL ql_elab: the fault changes nothing')
    new[f] = scratch(f, t)
hdl = [new.get(f, f) for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
mac.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', rd('de25/ip/make-ip.sh'), re.M).group(1))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
# the driver check's front end takes no non-blocking assignment in an initial block: the simulation-only zeros of fx68k.sv
f = [f for f in hdl if f.endswith('rtl/fx68k/fx68k.sv')][0]
t = once(rd(f), r"(regs68[LH]\[i\]) <= '0;", r"\1 = '0;", 2)
t = once(t, r'"(micro|nano)rom\.mem"', r'"rtl/fx68k/\1rom.mem"', 2)      # Quartus looks beside the source
scratch('rtl/fx68k/fx68k.sv', t, 'y')
# the framework's stand-ins; its one-output core PLL becomes this core's
t = once(rd('tb/de25/de25_stubs.sv'), r'^module de25_pll_core\(.*?^endmodule\n', '')
open(O + '/stubs.sv', 'w').write(t + '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign {outclk_0, outclk_1} = {2{refclk & ~rst}};
assign locked = ~rst;
endmodule
''')
# the 8049's netlist is Verilog 2005 and has its generic built in; the instance names it by position
t = once(rd(O + '/t8049.v'), r'^module t8049_notri\b', 'module t8049_notri #(parameter gate_port_input_g = 1)')
open(O + '/t8049_nl.v', 'w').write('`begin_keywords "1364-2005"\n' + re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t) + '\n`end_keywords\n')
print('ql_elab: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
D=$(tr '\n' ' ' < "$O/defs"); INC="-I$O -I. -Irtl/fx68k -Isys/de25 -Isys"
# shellcheck disable=SC2046,SC2086
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM $D $INC \
	--top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" tb/de25/ql_syncram.sv $(cat "$O/files") "$O/t8049_nl.v" "$O/ascal.v" \
	> "$O/verilator.log" 2>&1 || :
FL="$D $INC $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/stubs.sv tb/de25/ql_syncram.sv $O/t8049_nl.v"
yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $FL" > "$O/slang.log" 2>&1 || :
FY=$(echo "$FL" | sed "s#\($O/m/\)*rtl/fx68k/fx68k\.sv#$O/y/rtl/fx68k/fx68k.sv#")
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --blackboxed-module altera_syncram \
	--blackboxed-module video_freak --keep-hierarchy --error-limit 0 --top emu $FY; proc; tee -o $O/check.log check; flatten; \
	opt_clean; memory -nomap; techmap; opt_clean; tee -o $O/loops.log check" > "$O/yosys.log" 2>&1 || :
for l in check loops; do [ -s "$O/$l.log" ] || cp "$O/yosys.log" "$O/$l.log"; done
sed -i "s#[^ ]*/[my]/\(rtl/\|QL\)#\1#g; s#$PWD/##g" "$O/verilator.log" "$O/slang.log"
python3 -B -I tb/de25/ql_elab_check.py "$O" tb/de25/ql_elab.allow
