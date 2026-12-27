#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of CoCo2_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the core's VHDL as GHDL's netlists (coco_nl.py), sys/ascal.vhd as tb/de25/top.sh builds it, the IP
# as stubs. Verilator reads it all; slang and yosys read `emu` for late, undriven and doubly driven nets, which Verilator
# misses. coco_lint_check.py judges the messages, coco_lint.allow has the allowances; six planted faults must be named.
# With `adc`, the same with COCO2_DE25_ADC and sys/ltc2308.sv, without the faults.
# usage: tb/de25/coco_lint.sh [adc]   env: DE25_TB_OUT; verilator, ghdl and yosys with slang on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "coco_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/coco_lint; mkdir -p "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -B -I tb/de25/coco_nl.py a5 "$O/vhdl_nl.v" "$O/ghdl" 2> "$O/nl.err" || { tail -5 "$O/nl.err"; echo "FAILED: coco_lint, the VHDL"; exit 1; }
python3 -I - "$O" "${1:-}" <<'EOP'
import re, sys
O, adc = sys.argv[1], sys.argv[2] == 'adc'
qip = open('de25/files_de25.qip').read()
def listed(kind, q):
    return [('de25/' + m).replace('de25/../', '') for m in
            re.findall(r'(?m)^set_global_assignment\s+-name\s+%s\s+\[file join \$::quartus\(qip_path\) (\S+)' % kind, q)]
open(O + '/stubs.sv', 'w').write(open('tb/de25/de25_stubs.sv').read() + '''
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "",
	width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
assign q_a = 0; assign q_b = 0;
endmodule
''')
files = [f for q in (open('de25/de25.qip').read(), qip) for f in listed('(?:SYSTEM)?VERILOG_FILE', q)]
assert 'CoCo2.sv' in files and 'de25/rtl/coco_ram_a5.sv' in files
if adc and 'sys/ltc2308.sv' not in files: files.insert(0, 'sys/ltc2308.sv')
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('CoCo2_DE25.qsf').read(), re.M)
if adc and 'COCO2_DE25_ADC=1' not in defs: defs.append('COCO2_DE25_ADC=1')
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: coco_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
# video_freak mixes = and <= on hinteger, which yosys refuses; hinteger is no array or port: changed in a copy, here only
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
D="$(cat "$O/defs") -I$O -I. -Irtl -Ide25 -Isys/de25 -Isys"
elab() { # DIR FILE COPY: elaborates with COPY in place of FILE; logs in DIR
	mkdir -p "$1"
	F=$(sed "s#^$2\$#$3#" "$O/files" | tr '\n' ' ')
	# shellcheck disable=SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PINCONNECTEMPTY $D --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" $F \
		"$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/vhdl_nl.v" > "$1/verilator.log" 2>&1 || :
	S="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $D $O/stubs.sv $O/vhdl_nl.v"
	F=$(sed "s#^$2\$#$3#; /^de25\/de25_top\.sv\$/d; /^sys\/sys_top\.v\$/d" "$O/files" | tr '\n' ' ')
	yosys -m slang -p "read_slang --ast-compilation-only $S $F" > "$1/slang.log" 2>&1 || :
	F=$(printf '%s' "$F" | sed "s#sys/video_freak\.sv#$O/video_freak_y.sv#")
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $S $F; hierarchy; proc; check" > "$1/yosys.log" 2>&1 || :
	python3 -B -I tb/de25/coco_lint_check.py "$1" "$O" tb/de25/coco_lint.allow > "$1/result" 2>&1
}
rc=0; elab "$O/port" CoCo2.sv CoCo2.sv || rc=1
cat "$O/port/result"
[ $rc = 0 ] || { echo "FAILED: coco_lint"; exit 1; }
# loops of the CPU, bit by bit, with its data input made from its address: Verilator calls the shared ALU a loop because it
# looks at whole words. The same with ADDR made from D (a planted loop) must be reported
cat > "$O/loop.v" <<'EOP'
module looptop(input clk, E, Q, a, b, c, d, e, f, output [15:0] ADDR, output RnW, BS, BA, AVMA, BUSY, LIC, output [7:0] DOut);
wire [7:0] D = {8{^ADDR ^ RnW}};
mc6809i cpu(.D(D), .DOut(DOut), .ADDR(ADDR), .RnW(RnW), .clk(clk), .E(E), .Q(Q), .BS(BS), .BA(BA), .nIRQ(a), .nFIRQ(b), .nNMI(c), .AVMA(AVMA),
	.BUSY(BUSY), .LIC(LIC), .nHALT(d), .nRESET(e), .nDMABREQ(f), .RegData());
endmodule
EOP
loops() { # CPU: the number of loops, or an error
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 20000 -DMISTER_DE25 --top looptop $1 $O/loop.v; hierarchy; proc; flatten; opt -fast; techmap; opt -fast; check" > "$O/loop.log" 2>&1 || { echo error; return; }
	grep -q '^Found and reported' "$O/loop.log" && grep -c 'logic loop' "$O/loop.log" || :
}
sed 's/^assign ADDR *= *addr_nxt;/assign ADDR = addr_nxt ^ {8'"'"'d0, D};/' rtl/mc6809i.v > "$O/loop_cpu.v"
if cmp -s rtl/mc6809i.v "$O/loop_cpu.v"; then echo "FAILED: coco_lint, loops: nothing planted"; exit 1; fi
n=$(loops rtl/mc6809i.v); m=$(loops "$O/loop_cpu.v")
echo "loops in the CPU, bit by bit: $n; with one planted: $m"
[ "$n" = 0 ] && [ "$m" != 0 ] && [ "$m" != error ] && [ -n "$m" ] || { tail -3 "$O/loop.log"; echo "FAILED: coco_lint, loops"; exit 1; }
fault() { # NAME FILE MESSAGE PYTHON_EDIT_OF_s: the same check must fail and print a line with MESSAGE
	d=$O/$1/${2%/*}; [ "$d" != "$O/$1/$2" ] || d=$O/$1; mkdir -p "$d"
	python3 -I -c "
s = o = open('$2', newline='').read()
$4
assert s != o
open('$O/$1/$2', 'w', newline='').write(s)" || { echo "FAIL fault $1 did not apply"; rc=1; return; }
	elab "$O/$1" "$2" "$O/$1/$2" && r=0 || r=1
	if [ $r = 1 ] && grep "^FAIL" "$O/$1/result" | grep -q "$3"; then echo "ok   fault $1: $(grep "^FAIL.*$3" "$O/$1/result" | head -1 | sed "s#$O/##g" | cut -c6-170)"
	else echo "FAIL fault $1 not seen"; head -3 "$O/$1/result"; rc=1; fi
}
if [ $# = 0 ]; then
	fault late_net rtl/dragoncoco.sv "slang.*load_cart.*before its declaration" "s = s.replace('wire        load_cart;\n', '').replace('\`ifdef MISTER_DE25\nassign load_cart', '\`ifdef MISTER_DE25\nwire load_cart; assign load_cart')"
	fault undriven_net CoCo2.sv "yosys.*sdram_data.*no driver" "s = s.replace('assign sdram_data = tape_hold;', '')"
	fault two_drivers CoCo2.sv "yosys.*onflicting.*hps_status" "s = s.replace('assign LED_DISK = 0;', 'assign LED_DISK = 0; assign hps_status[3] = RESET;')"
	fault narrow_net rtl/dragoncoco.sv "acia_dout" "s = s.replace('wire  [7:0] acia_dout;', 'wire  [6:0] acia_dout;')"
	fault open_input rtl/dragoncoco.sv "rdclocken" "s = s.replace('		.wrclocken(1\'b1),\n		.rdclocken(1\'b1),\n', '		.wrclocken(1\'b1),\n', 1)"
	fault latch rtl/dragoncoco.sv "yosys.*logic loop in module dragoncoco" "s = s.replace('     default:    cpu_din64 =  8\'hff;\n', '')"
fi
[ $rc = 0 ] && echo "PASSED: coco_lint${1:+ $1}" || { echo "FAILED: coco_lint"; exit 1; }
