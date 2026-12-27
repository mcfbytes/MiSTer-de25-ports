#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core: every macro of FM-7_DE25.qsf, every Verilog file of de25/de25.qip and
# de25/files_de25.qip, the framework's bench stubs for the IP, sys/ascal.vhd (the only VHDL) as GHDL's netlist. Verilator
# lints it: an error, an implicit net, an undriven, multiply driven or cut net, an open input, a latch or a loop in the core
# fails, but for tb/de25/fm7_lint.allow. slang and yosys then read emu for late-declared, undriven and doubly driven nets,
# which Verilator does not report. Planted faults must be seen. Nothing is simulated.
# usage: tb/de25/fm7_lint.sh [quick]   (quick: no planted faults)   env: DE25_TB_OUT; verilator 5, ghdl and yosys with slang on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "fm7_lint.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/fm7_lint; rm -rf "$O"; mkdir -p "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err" || { cat "$O/ascal_nl.err"; echo "FAILED: fm7_lint, ascal"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
# the framework's stubs with a two-output de25_pll_core, and Altera's RAM as ram_a5.sv's one-port form uses it
s = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert t != s
open(O + '/stubs.sv', 'w').write(t + '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign locked = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'FM-7_MiSTer.sv' in files and 'de25/rtl/de25_ev.sv' in files
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('FM-7_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: fm7_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
# yosys refuses video_freak's mix of = and <= on hinteger: changed in a copy, for yosys only
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
cmp -s sys/video_freak.sv "$O/video_freak_y.sv" && { echo "FAILED: fm7_lint, video_freak.sv has changed"; exit 1; }
elab() { # NAME [FILE COPY]: the findings go to $O/NAME.bad, true if there are none; COPY stands in FILE's place
	d=$O/$1; mkdir -p "$d"
	f=$(cat "$O/files"); [ -z "${2:-}" ] || f=$(printf '%s\n' "$f" | sed "s#^$2\$#$3#")
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME $(cat "$O/defs") -I"$O" -I. -Ide25 -Isys/de25 -Isys -Irtl \
		--top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" $f "$O/ascal_wrap.sv" "$O/ascal_nl.v" > "$d/verilator.log" 2>&1 </dev/null || :
	# emu alone: the framework's modules under it, the scaler and the IP are not
	c=$(printf '%s\n' $f | grep -v '^de25/de25_top.sv$'); y=$(printf '%s\n' $c | sed "s#^sys/video_freak.sv\$#$O/video_freak_y.sv#")
	SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(cat "$O/defs") -I. -I$O -Ide25 -Isys/de25 -Isys -Irtl"
	yosys -m slang -p "read_slang --ast-compilation-only $SL $O/stubs.sv $(echo $c)" > "$d/slang.log" 2>&1 </dev/null || :
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL $O/stubs.sv $(echo $y); hierarchy; proc; check" > "$d/yosys.log" 2>&1 </dev/null || :
	# loops in the core, bit by bit: Verilator's UNOPTFLAT looks at whole words
	case $1 in base|loop) yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $(echo "$SL" | sed 's/--top emu/--top core/') $O/stubs.sv $(echo $y); hierarchy; proc; flatten; opt_clean; techmap; opt; check" > "$d/loops.log" 2>&1 </dev/null || :;; esac
	python3 -I -B tb/de25/fm7_lint_check.py "$d" "$O" "${2:-}" "${3:-}" > "$O/$1.bad"
}
rc=0
elab base || rc=1
grep -c '^%Warning' "$O/base/verilator.log" | sed 's/^/verilator -Wall: warnings /'
cut -c1-240 "$O/base.bad"
[ "${1:-}" = quick ] && { [ $rc = 0 ] && echo "PASSED: fm7_lint quick" || echo "FAILED: fm7_lint"; exit $rc; }
n=0; mkdir -p "$O/plant"
while IFS='%' read -r name file from to want; do
	n=$((n + 1)); mkdir -p "$O/plant/$name"; p=$O/plant/$name/$(basename "$file")
	F="$file" A="$from" B="$to" P="$p" python3 -I -c "
import os
s = open(os.environ['F'], newline='', encoding='latin-1').read(); a = os.environ['A']
assert s.count(a) == 1, s.count(a)
open(os.environ['P'], 'w', newline='', encoding='latin-1').write(s.replace(a, os.environ['B']))" || { echo "FAIL fault $name did not apply"; rc=1; continue; }
	elab "$name" "$file" "$p" && { echo "FAIL fault $name: not caught"; rc=1; continue; }
	if grep -v '^stale' "$O/$name.bad" | grep -qE "$want"; then echo "ok   fault $name: $(grep -E "$want" "$O/$name.bad" | head -1 | cut -c1-160)"
	else echo "FAIL fault $name: another message"; head -3 "$O/$name.bad"; rc=1; fi
done <<'F'
undriven%rtl/ROMS.v%assign BTRDYn = 1'b0;%%BTRDYn
driven_twice%rtl/SDRAM_MUX.v%assign SD_WE   = DL_WR;%assign SD_WE = DL_WR; assign SD_WE = TAPE_RD;%SD_WE
open_input%rtl/core.v%.EV0_3        ( EV0_3        ),%%EV0_3
declared_late%rtl/MB60H010.v%reg [9:0] xx; // before its first use%%xx
implicit_net%rtl/core.v%wire main_e_fall; %//%main_e_fall
loop%rtl/PERIPHERAL.v%wire s0 = ~m10[6];%wire s0 = ~m10[6] | (s0 & RESETBn);%^FAIL loops
cut_port%rtl/core.v%wire [15:0] SADDRBUS;%wire [14:0] SADDRBUS;%SADDRBUS
F
[ $rc = 0 ] && echo "PASSED: fm7_lint, $n planted faults caught" || { echo "FAILED: fm7_lint"; exit 1; }
