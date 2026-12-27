#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of SVI328_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the VHDL as GHDL's netlists (svi_ghdl.sh; sys/ascal.vhd as tb/de25/top.sh builds it), the IP as
# stubs. Verilator and slang read it, and yosys checks the drivers of every net of `emu`. In the core's own files an error,
# an implicit, undriven or multiply driven net, a latch, a missing pin, a name before its declaration or a lost bit fails,
# unless it is named below with its reason. Planted faults must each be reported.
# With `adc`, SVI_TAPE_ADC and sys/ltc2308.sv are added if the project does not have them; it does (de25/NOTES.md).
# usage: tb/de25/svi_lint.sh [adc]   env: DE25_TB_OUT; verilator, ghdl and yosys (with slang) on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "svi_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/svi_lint; mkdir -p "$O"
sh tb/de25/svi_ghdl.sh netlist "$O/core_nl.vg"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" "${1:-}" <<'EOP'
import re, sys
O, adc = sys.argv[1], sys.argv[2] == 'adc'
# the framework's stubs with a two-output de25_pll_core and a RAM block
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
assert 'Svi328.sv' in files and 'de25/rtl/sdram_a5.sv' in files
if adc and 'sys/ltc2308.sv' not in files: files.insert(0, 'sys/ltc2308.sv')
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('SVI328_DE25.qsf').read(), re.M)
if adc and 'SVI_TAPE_ADC=1' not in defs: defs.append('SVI_TAPE_ADC=1')
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: svi_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
HOST='tb/de25/hps_subsys_bfm.sv'
# messages of the core's own files: not the netlists, stubs, bench, or the framework (sys/, de25/de25_top.sv)
own() { sed "s#$O/m[0-9]*/##" | grep -v 'core_nl.vg\|ascal_nl\|ascal_wrap\|stubs.sv\|hps_subsys_bfm\|^sys/\|[: ]sys/\|de25/de25_top.sv' | sed "s#$O/##" | sort -u; }
# pins of hps_io, cv_console and ltc2308_tape that upstream leaves open too (hps_io's open inputs read 0; save_idle, DE25 only: "not known"), and ram_a5.sv's unused output
OPEN="Svi328.sv:[0-9:]* Instance has missing pin: '\(adc_data\|adc_sync\|joystick_[2-5]\|joystick_[lr]t*_analog_[0-5]\|joystick_[0-5]_rumble\|joystick_[0-5]_ffb\|paddle_[0-5]\|spinner_[0-5]\|EXT_BUS\|RTC\|TIMESTAMP\|direct_video\|ioctl_din\|ioctl_file_ext\|ioctl_rd\|ioctl_upload\|ioctl_upload_index\|ioctl_upload_req\|status_in\|status_set\|video_rotated\|new_vmode\|save_idle\|sdram_sz\|ps2_kbd_clk_in\|ps2_kbd_clk_out\|ps2_kbd_data_in\|ps2_kbd_data_out\|ps2_kbd_led_status\|ps2_kbd_led_use\|ps2_mouse\|ps2_mouse_clk_in\|ps2_mouse_clk_out\|ps2_mouse_data_in\|ps2_mouse_data_out\|ps2_mouse_ext\|uart_mode\|uart_speed\|col_o\|blank_n_o\|comp_sync_n_o\|por_n_o\)'\|de25/rtl/ram_a5.sv:.*missing pin: 'q_a'"
# FILE and source text of each connection narrower than its value:
#  ioctl_index, ioctl_addr: hps_io gives 16 and 27 bits; the menu index is 8 bits, the SDRAM map 32 MB
#  sd_buff_addr: the blocks have 512 bytes;  dout(sdr_dout): the controller swaps the bytes, so the wanted one is the low one
#  data_ready_delay[CAS_LATENCY]: a 3-bit constant of value 2 as the index of [2:0]
WIDE='^Svi328.sv .*\.\(ioctl_index(ioctl_index)\|ioctl_addr(ioctl_addr)\|sd_buff_addr(sd_buff_addr)\|dout(sdr_dout)\),\|^sdram_a5.sv .*data_ready_delay\[CAS_LATENCY\]'
# the variable both loops of the framework's a5_tdp share: not a net
LOOPVAR='conflicting drivers for a5_tdp$emu\.sv801\.drive\[[01]\]\.fdc\.genblk1\.sbuf\.ram\.\\i \['
FLATOPEN='^Warning: Wire emu\.\\hps_io\.\(EXT_BUS\|ioctl_din\|ioctl_upload_index\|ioctl_upload_req\|joystick_[0-5]_rumble\|ps2_kbd_led_status\|ps2_kbd_led_use\|save_idle\|status_in\|status_set\|video_calc\.new_vmode\|video_calc\.video_rotated\) is used but has no driver'
# yosys' front end stops at the CPU's `input tri0/tri1`; cv_console connects every such pin, so plain inputs say the same
sed 's/^\( *input  \)tri[01] /\1wire /' rtl/t80sv/t80sv_all.sv > "$O/t80sv_all.sv"
! grep -q '^[^/]*\btri[01]\b' "$O/t80sv_all.sv" || { echo "FAILED: svi_lint, a tri0 or tri1 is left"; exit 1; }
# judge DIR FILE: prints what is wrong with the core when DIR's copy takes FILE's place (none given: the core); the logs go to DIR
judge() {
	L=$1; mkdir -p "$L"; fl=$(cat "$O/files"); [ -z "${2:-}" ] || fl=$(sed "s#^$2\$#$L/${2##*/}#" "$O/files")
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PINCONNECTEMPTY $(cat "$O/defs") -I"$O" -I. -Irtl -Ide25 -Isys/de25 -Isys --top-module de25_top \
		$HOST "$O/stubs.sv" $fl "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/core_nl.vg" > "$L/lint.log" 2>&1 || true
	grep -q '^%Warning' "$L/lint.log" || echo "verilator said nothing"
	grep '^%Error' "$L/lint.log" | head -20 || :
	grep '^%Warning-\(IMPLICIT\|PINNOTFOUND\|UNDRIVEN\|MULTIDRIVEN\|LATCH\|COMBDLY\|SELRANGE\|PINMISSING\|UNOPTFLAT\|INITIALDLY\|BLKSEQ\)' "$L/lint.log" | own | grep -v "$OPEN" || :
	# lost bits: a vector tested for not-zero loses none; the others are named in WIDE, with the reason
	grep '^%Warning-WIDTH' "$L/lint.log" | own | grep 'WIDTHTRUNC\|Output port' | grep -v 'Logical operator' | while IFS= read -r m; do
		f=$(echo "$m" | cut -d: -f2 | tr -d ' '); l=$(echo "$m" | cut -d: -f3); [ -f "$f" ] || f=$L/$f
		t=$(sed -n "${l}p" "$f"); printf '%s %s\n' "$(basename "$f")" "$t" | grep -q "$WIDE" || printf '%s | %s\n' "$m" "$t"
	done
	# slang reads the text as IEEE 1800 does: a name before its declaration, or two drivers, is an error
	# shellcheck disable=SC2046,SC2086
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top de25_top $(cat "$O/defs") -I$O -I. -Irtl -Ide25 \
		-Isys/de25 -Isys $HOST $O/stubs.sv $(echo $fl) $O/ascal_wrap.sv $O/ascal_nl.v $O/core_nl.vg" > "$L/slang.log" 2>&1 || true
	grep -q ' ERROR: .*before its declaration' "$L/slang.log" || echo "slang said nothing, not even about sys/hps_io.sv"
	grep -a ' ERROR: ' "$L/slang.log" | own | grep -v '^ERROR: Design elaboration failed' || :
	# yosys, over `emu`: a net without a driver, or with two. video_freak is a box: this front end refuses its assignments
	# shellcheck disable=SC2046,SC2086
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 \
		--keep-hierarchy --error-limit 0 --top emu --blackboxed-module video_freak $(cat "$O/defs") -I$O -I. -Irtl -Ide25 -Isys/de25 -Isys $O/stubs.sv $O/core_nl.vg \
		$(echo $fl | tr ' ' '\n' | sed "s#^rtl/t80sv/#$O/#" | grep -v 'de25_top.sv\|sys_top' | tr '\n' ' ')" -p 'proc; check' > "$L/check.log" 2>&1 || true
	grep -q '^Found and reported [0-9]* problems' "$L/check.log" || { echo "yosys check did not run"; grep -a -m5 'error\|ERROR' "$L/check.log"; }
	grep '^Warning: \(Wire\|multiple\|found logic loop\|Drivers\)' "$L/check.log" | sort -u | grep -v "$LOOPVAR" || :
}
r=$(judge "$O/m0")
echo "verilator -Wall: $(grep -c '^%Warning' "$O/m0/lint.log" || :) warnings, $(grep -c '^%Error' "$O/m0/lint.log" || :) errors; slang: $(grep -c ' ERROR: .*before its declaration' "$O/m0/slang.log" || :) names before their declaration, all in sys/ unless listed; yosys: $(sed -n 's/^Found and reported //p' "$O/m0/check.log")"
if [ -n "$r" ]; then printf '%s\n' "$r" | head -60; echo "FAILED: svi_lint"; exit 1; fi
# once more with the hierarchy gone and gates in place of words: a loop through modules, a second driver on an inout. The
# buses of hps_io that upstream leaves open are named again there (each is in OPEN)
flat=$(yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 \
	--keep-hierarchy --error-limit 0 --top emu --blackboxed-module video_freak $(cat "$O/defs") -I$O -I. -Irtl -Ide25 -Isys/de25 -Isys $O/stubs.sv $O/core_nl.vg \
	$(sed "s#^rtl/t80sv/#$O/#" "$O/files" | grep -v 'de25_top.sv\|sys_top' | tr '\n' ' ')" -p 'proc; flatten; techmap; opt_clean; check' < /dev/null 2>&1 |
	tee "$O/flat.log" | sed -n '/Executing CHECK pass/,$s/ \[[0-9]*\]//p; /Executing CHECK pass/,$p' | grep '^Warning: \|^    ' | sort -u | grep -v "$FLATOPEN" || :)
grep -q '^Found and reported [0-9]* problems' "$O/flat.log" || flat="the flat check did not run $flat"
if [ -n "$flat" ]; then printf '%s\n' "$flat" | head -60; echo "FAILED: svi_lint, flat"; exit 1; fi
if [ "${1:-}" = adc ]; then echo "PASSED: svi_lint adc"; exit 0; fi
# NAME ; FILE ; the message it must cause ; the edit
cat > "$O/faults" <<'F'
implicit_net;Svi328.sv;IMPLICIT.*sdram_rdy;s,^wire        sdram_rdy.,,
late_declaration;Svi328.sv;tape_in.*before its declaration;/^wire         tape_in.$/d
late_in_wd1793;rtl/sv801/wd1793.sv;buff_rd.*before its declaration;s/^reg         buff_rd.$//;s/^reg         step_direction/reg buff_rd;&/
undriven;Svi328.sv;Wire emu.*show80.*no driver;s/^wire show80 = .*/wire show80;/
two_drivers;Svi328.sv;multiple.*pending;s/^assign play = ~motor.$/&assign pending = play;/
narrow_port;Svi328.sv;WIDTH.*vram_a;s/^wire \[13:0\] vram_a.$/wire [12:0] vram_a;/
unknown_pin;Svi328.sv;PINNOTFOUND.*redy;s/\.ready(sdram_rdy)/.redy(sdram_rdy)/
F
plant() {
	IFS=';' read -r name file want expr <<L
$(sed -n "${1}p" "$O/faults")
L
	[ "$name" ] && mkdir -p "$O/m$1" && sed "$expr" "$file" > "$O/m$1/${file##*/}"
	if cmp -s "$file" "$O/m$1/${file##*/}"; then echo "FAIL fault $name: the edit matched nothing"; return; fi
	judge "$O/m$1" "$file" > "$O/m$1/said"
	if w=$(grep -m1 "$want" "$O/m$1/said"); then printf 'ok   fault %s: %s\n' "$name" "$(printf '%s\n' "$w" | cut -c1-150)"
	else echo "FAIL fault $name: not reported as '$want'"; head -3 "$O/m$1/said"; fi
}
n=$(wc -l < "$O/faults"); i=0
while [ $i -lt "$n" ]; do i=$((i + 1)); mkdir -p "$O/m$i"; plant $i > "$O/m$i/verdict" 2>&1 & done
wait
cat "$O"/m[1-9]/verdict
[ "$(cat "$O"/m[1-9]/verdict | grep -c '^ok ')" = "$n" ] && echo "PASSED: svi_lint, $n planted faults seen" || { echo "FAILED: svi_lint"; exit 1; }
