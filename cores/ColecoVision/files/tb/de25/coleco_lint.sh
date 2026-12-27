#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of ColecoVision_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the VHDL as GHDL's netlists (coleco_ghdl.sh; sys/ascal.vhd as tb/de25/top.sh builds it), the IP as
# stubs. Verilator and slang read it, and yosys checks the drivers of every net of `emu`. In the core's own files an error, an implicit, undriven or multiply driven net, a
# latch, a missing pin, a name before its declaration or a lost bit fails, unless it is named below with its reason.
# usage: tb/de25/coleco_lint.sh   env: DE25_TB_OUT; verilator, ghdl and yosys (with slang) on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "coleco_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/coleco_lint; mkdir -p "$O"
sh tb/de25/coleco_ghdl.sh netlist "$O/core_nl.vg"
{ echo "(* blackbox *)"; sed -n '/^module cv_console$/,/);$/p' "$O/core_nl.vg"; echo endmodule; } > "$O/box.sv"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
# the framework's stubs with a two-output de25_pll_core, a RAM block, and ram_a5.vhd's spram as Verilog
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
module spram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ", mem_name = "MEM")
	(input wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data = 0,
	input wire enable = 1'b1, input wire wren = 1'b0, output wire [data_width-1:0] q, input wire cs = 1'b1);
a5_spram_sz #(addr_width, data_width, 2**addr_width, mem_init_file, mem_name) ram(.*);
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
# the stub `spram` stands in for ram_a5.vhd's entity: the same generics and ports in the same order
ent = re.search(r'ENTITY spram IS(.*?)END spram;', open('de25/rtl/ram_a5.vhd').read(), re.S).group(1)
assert re.findall(r'^\s*(\w+)\s*:', ent, re.M) == ['addr_width', 'data_width', 'mem_init_file', 'mem_name',
    'clock', 'address', 'data', 'enable', 'wren', 'q', 'cs'], ent
assert 'ColecoVision.sv' in files and 'de25/rtl/sdram_a5.sv' in files
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('ColecoVision_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: coleco_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
HOST='tb/de25/hps_subsys_bfm.sv'
# messages of the core's own files: not the netlists, stubs, bench, or the framework (sys/, de25/de25_top.sv)
own() { sed "s#$O/m[0-9]*/##" | grep -v 'core_nl.vg\|ascal_nl\|ascal_wrap\|stubs.sv\|hps_subsys_bfm\|^sys/\|[: ]sys/\|de25/de25_top.sv' | sed "s#$O/##" | sort -u; }
# pins of hps_io and of cv_console that upstream leaves open too; hps_io's open inputs read 0
OPEN="^.*ColecoVision.sv:[0-9:]* Instance has missing pin: '\(joystick_[2-5]\|joystick_[lr]t*_analog_[0-5]\|joystick_[0-5]_rumble\|joystick_[0-5]_ffb\|paddle_[0-5]\|spinner_[0-5]\|EXT_BUS\|RTC\|TIMESTAMP\|direct_video\|ioctl_din\|ioctl_file_ext\|ioctl_rd\|ioctl_upload\|ioctl_upload_index\|ioctl_upload_req\|status_menumask\|video_rotated\|new_vmode\|sdram_sz\|ps2_kbd_clk_in\|ps2_kbd_clk_out\|ps2_kbd_data_in\|ps2_kbd_data_out\|ps2_kbd_led_status\|ps2_kbd_led_use\|ps2_mouse\|ps2_mouse_clk_in\|ps2_mouse_clk_out\|ps2_mouse_data_in\|ps2_mouse_data_out\|ps2_mouse_ext\|uart_mode\|uart_speed\|bios_rom_ce_n_o\|cpu_ram_rd_n_o\|cart_en_80_n_o\|cart_en_a0_n_o\|cart_en_c0_n_o\|cart_en_e0_n_o\|cart_en_sg1000_n_o\|col_o\|blank_n_o\|comp_sync_n_o\)'"
# judge CORE.sv: prints what is wrong with it; nothing printed is a pass
judge() {
	fl=$(sed "s#^ColecoVision.sv\$#$1#" "$O/files")
	# the core's netlist (.vg) is read as Verilog 2005: cv_ctrl has a signal named `int`
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PINCONNECTEMPTY +1364-2005ext+vg $(cat "$O/defs") -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top \
		$HOST "$O/stubs.sv" $fl "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/core_nl.vg" > "$O/lint.log" 2>&1 || true
	grep -q '^%Warning' "$O/lint.log" || echo "verilator said nothing"
	grep '^%Error' "$O/lint.log" | head -20 || :
	grep '^%Warning-\(IMPLICIT\|PINNOTFOUND\|UNDRIVEN\|MULTIDRIVEN\|LATCH\|COMBDLY\|SELRANGE\|PINMISSING\|UNOPTFLAT\|INITIALDLY\)' "$O/lint.log" | own |
		grep -v "$OPEN\|de25/rtl/ram_a5.sv:.*missing pin: 'q_a'" || :
	# lost bits: a vector tested for not-zero loses none; the others are named in WIDE below, with the reason
	grep '^%Warning-WIDTH' "$O/lint.log" | own | grep 'WIDTHTRUNC\|Output port' | grep -v 'Logical operator' | while IFS= read -r m; do
		f=$(echo "$m" | cut -d: -f2 | tr -d ' '); l=$(echo "$m" | cut -d: -f3); [ -f "$f" ] || f="$O/$f"
		t=$(sed -n "${l}p" "$f"); echo "$(basename "$f") $t" | grep -q "$WIDE" || echo "$m | $t"
	done
	# slang reads the Verilog as IEEE 1800 does: a name before its declaration, or two drivers, is an error.
	# The two netlists are not given to it, so their modules are unknown there; sys/ is the framework's own matter
	# shellcheck disable=SC2046
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top de25_top $(cat "$O/defs") -I$O -I. -Ide25 \
		-Isys/de25 -Isys $HOST $O/stubs.sv $(echo $fl) $O/ascal_wrap.sv" > "$O/slang.log" 2>&1 || true
	grep -q 'unknown module .cv_console' "$O/slang.log" || echo "slang did not reach the core"
	# a run of its own finds what neither reports: a net of `emu` with no driver, or with two. cv_console is a
	# box here, and so is video_freak, whose mixed assignments this front end refuses (verilator reads both)
	# shellcheck disable=SC2046
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 \
		--keep-hierarchy --error-limit 0 --top emu --blackboxed-module cv_console --blackboxed-module video_freak $(cat "$O/defs") -I$O -I. -Ide25 -Isys/de25 -Isys $O/stubs.sv $O/box.sv \
		$(echo $fl | tr ' ' '\n' | grep -v 'de25_top.sv\|sys_top' | tr '\n' ' ')" -p 'proc; check' > "$O/check.log" 2>&1 || true
	grep -q '^Found and reported [0-9]* problems' "$O/check.log" || { echo "yosys check did not run"; grep -a -m3 'ERROR' "$O/check.log"; }
	grep '^Warning: \(Wire\|multiple\|found logic loop\|Drivers\)' "$O/check.log" | sort -u || :
	grep -a ' ERROR: ' "$O/slang.log" | own | grep -v "unknown module 'cv_console'\|^ERROR: Design elaboration failed" || :
}
# FILE and source text of each connection narrower than its value:
#  joya_kb, joyb_kb: 20 bits of `joy | {20 bits}`, joy being 32 wide: 20 buttons
#  ioctl_index, ioctl_addr: hps_io gives 16 and 27 bits; the menu index is 8 bits, the SDRAM map 32 MB
#  dout(cart_d): the controller swaps the bytes, so the wanted one is always the low one
#  data_ready_delay[CAS_LATENCY]: a 3-bit constant of value 2 as the index of [2:0]
WIDE='^\(ColecoVision\).sv \(wire \[19:0\] joy[ab]_kb = \|.*\.ioctl_index(ioctl_index)\|.*\.ioctl_addr(ioctl_addr)\|.*\.dout(cart_d)\)\|^sdram_a5.sv .*data_ready_delay\[CAS_LATENCY\]'
r=$(judge ColecoVision.sv)
echo "verilator -Wall: $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors; slang: $(grep -c ' ERROR: .*before its declaration' "$O/slang.log" || :) forward references, all in sys/ unless listed"
if [ -n "$r" ]; then echo "$r" | head -60; echo "FAILED: coleco_lint"; exit 1; fi
# planted faults: each must be reported
n=0; fail=0
while IFS='|' read -r name want expr; do
	n=$((n + 1)); mkdir -p "$O/m$n"; sed "$expr" ColecoVision.sv > "$O/m$n/ColecoVision.sv"
	if cmp -s ColecoVision.sv "$O/m$n/ColecoVision.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	judge "$O/m$n/ColecoVision.sv" > "$O/m$n/said"
	if r=$(grep -m1 "$want" "$O/m$n/said"); then echo "ok   fault $name: $(echo "$r" | sed "s#$O/##" | cut -c1-150)"
	else echo "FAIL fault $name: not reported as '$want'"; head -3 "$O/m$n/said"; fail=1; fi
done <<'F'
implicit_net|IMPLICIT.*sdram_ready|s,^wire         sdram_ready;,,
late_declaration|ss_frz.*before its declaration|/^wire         ss_frz;/d;s/^reg         ss_mounted = 0;/wire ss_frz;\n&/
undriven|Wire emu.*scale.*no driver|s/^assign scale = status.9:7.;//
two_drivers|multiple.*scale|s/^assign scale = status.9:7.;/&\nassign scale = 3'd1;/
narrow_port|WIDTH.*ss_ram_a|s/^wire  .14:0. ss_ram_a;/wire [12:0] ss_ram_a;/
unknown_pin|PINNOTFOUND.*redy|s/\.ready(sdram_ready)/.redy(sdram_ready)/
F
[ $fail = 0 ] && echo "PASSED: coleco_lint, $n planted faults seen" || { echo "FAILED: coleco_lint"; exit 1; }
