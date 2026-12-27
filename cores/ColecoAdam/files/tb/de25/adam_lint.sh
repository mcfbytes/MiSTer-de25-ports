#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of ColecoAdam_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the two VHDL sound chips and sys/ascal.vhd as GHDL's netlists, the IP as stubs. Verilator and slang
# read it, and yosys checks the drivers of every net of `emu`. In the core's own files an error, an implicit, undriven or
# multiply driven net, a latch, a missing pin, a name before its declaration or a lost bit fails, unless it is named below
# with its reason. Each planted fault must be reported.
# usage: tb/de25/adam_lint.sh [uart]   (uart: with MISTER_DE25_UART, the other side of the core's seam)
# env: DE25_TB_OUT; verilator, ghdl and yosys (with slang) on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "adam_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/adam_lint; mkdir -p "$O"
nl() { # ENTITY GHDL_OPTIONS...: the netlist as module ENTITY_nl
	e=$1; shift
	tr -cd '\11\12\15\40-\176' < "de25/rtl/${e}_a5.vhd" > "$O/$e.vhd"
	ghdl --synth --std=08 -frelaxed --latches --out=verilog "$@" "$O/$e.vhd" -e "$e" > "$O/$e.v" 2> "$O/$e.err" || { cat "$O/$e.err"; echo "FAILED: adam_lint, $e"; exit 1; }
	grep -i 'latch\|warning' "$O/$e.err" | head -10 || :
	sed -i "s/^module $e\$/module ${e}_nl/;s/^module $e /module ${e}_nl /" "$O/$e.v"
	grep -q "^module ${e}_nl" "$O/$e.v" || { echo "FAILED: adam_lint, no netlist module of $e"; exit 1; }
}
nl sn76489_audio -gMIN_PERIOD_CNT_G=17
nl ym2149_audio
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" "${1:-}" <<'EOP'
import re, sys
O = sys.argv[1]
# the framework's stubs with a two-output de25_pll_core, a RAM block, and the sound chips' entities around their netlists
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
module sn76489_audio #(parameter MIN_PERIOD_CNT_G = 6) (input wire clk_i, en_clk_psg_i, ce_n_i, wr_n_i, output wire ready_o,
	input wire [7:0] data_i, output wire [11:0] ch_a_o, ch_b_o, ch_c_o, noise_o, output wire [13:0] mix_audio_o, pcm14s_o);
initial if (MIN_PERIOD_CNT_G != 17) $error("MIN_PERIOD_CNT_G is not 17, the netlist's");
sn76489_audio_nl nl(.*);
endmodule
module ym2149_audio (input wire clk_i, en_clk_psg_i, sel_n_i, reset_n_i, bc_i, bdir_i, input wire [7:0] data_i, output wire [7:0] data_r_o,
	input wire [7:0] io_a_i = 8'hFF, input wire [7:0] io_b_i = 8'hFF, output wire [7:0] io_a_o, io_b_o, output wire [11:0] ch_a_o, ch_b_o, ch_c_o,
	output wire [13:0] mix_audio_o, pcm14s_o);
ym2149_audio_nl nl(.*);
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'ColecoAdam.sv' in files and 'de25/rtl/adam_ram_a5.sv' in files
# cv_console.sv gives Verilator other sound chips: elaborate what Quartus reads
for i, f in enumerate(files):
    t = open(f, encoding='latin1').read()
    if f.startswith('rtl/') and '`ifdef VERILATOR' in t:
        files[i] = O + '/' + f.split('/')[-1]
        open(files[i], 'w', encoding='latin1').write(t.replace('`ifdef VERILATOR', '`ifdef NOT_FOR_QUARTUS'))
assert O + '/cv_console.sv' in files
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('ColecoAdam_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
if sys.argv[2] == 'uart':
    defs.append('MISTER_DE25_UART=1')
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: adam_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
HOST=tb/de25/hps_subsys_bfm.sv
# messages of the core's own files: not the netlists, stubs, bench, or the framework (sys/, de25/de25_top.sv, the RAM block)
own() { sed "s#$O/m[0-9]*/##;s#$O/##" | grep -v 'audio\.v[: ]\|ascal_nl\|ascal_wrap\|stubs\.sv\|hps_subsys_bfm\|^sys/\|[: ]sys/\|de25/de25_top\.sv\|de25/rtl/ram_a5\.sv' | sort -u; }
# pins that upstream leaves open too: hps_io's (an open input reads 0) and outputs of the core's own modules
OPEN="ColecoAdam\.sv:[0-9:]* Instance has missing pin: '\(joystick_[2-5]\|joystick_[lr]_analog_[2-5]\|joystick_[lr]t_analog_[0-5]\|joystick_[0-5]_rumble\|joystick_[0-5]_ffb\|paddle_[0-5]\|spinner_[2-5]\|EXT_BUS\|RTC\|TIMESTAMP\|direct_video\|info\|info_req\|ioctl_din\|ioctl_file_ext\|ioctl_rd\|ioctl_upload\|ioctl_upload_index\|ioctl_upload_req\|status_in\|status_set\|status_menumask\|video_rotated\|new_vmode\|sdram_sz\|save_idle\|sd_blk_cnt\|ps2_kbd_[a-z_]*\|ps2_mouse[a-z_]*\)'"
# outputs left open, and four inputs of the RAM wrappers (byteena, enable) that adam_ram_a5.sv does not read
OPEN2="Instance has missing pin: '\(byteena_[ab]\|enable_[ab]\|bios_rom_ce_n_o\|eos_rom_ce_n_o\|writer_rom_ce_n_o\|cpu_ram_rd_n_o\|cpu_upper_ram_rd_n_o\|blank_n_o\|col_o\|comp_sync_n_o\|ch_[abc]_o\|noise_o\|pcm14s_o\|io_[ab]_o\|clk_en_3m58_o\)'"
# FILE and source text of each connection or assignment narrower than its value, all of them upstream's:
#  status, ioctl_index, ioctl_addr, sd_buff_addr: hps_io gives 128, 16, 27 and 14 bits; the menu has 32, the index is 8, the
#    SDRAM map 32 MB, a slot's block 512 bytes
#  eos_rom_a_o: 13 of the CPU's 14 address bits; eos_a[13] is tied to 0 in ColecoAdam.sv
#  max_dcb: 4 of 8 bits, 15 blocks at most; the loop variables i, below 15; dcb_base_cmd: 16 bits of an address
#  disk_dev: 4 bits, 0 to 7; diskid, done_dev: 0 to 3 where they index the four disks; disk_addr: data_counter is at most 512, and 512 is not written
#  vdp18_ctrl.sv: a sum of the 9-bit pixel counter
WIDE='^ColecoAdam\.sv .*\.\(status(status)\|ioctl_index(ioctl_index)\|ioctl_addr(ioctl_addr)\|sd_buff_addr(sd_buff_addr)\)\|^cv_console\.sv .*assign eos_rom_a_o \|^cv_adamnet\.sv .*\(assign max_dcb =\|dcb_dev  *<= i;\|dcb_cmd_dev  *<= i;\|fj_dev <= i;\|diskid  *<= {\|dcb_base_cmd\[i\]  *<=\|dcb_add_code <= i;\|\[disk_dev\]\|disk_addr  *<= data_counter;\|disk_lastblock\[\(diskid\|done_dev\)\]\)\|^vdp18_ctrl\.sv .*signed'
drivers() { # TOP BOXES FILES
	# shellcheck disable=SC2046,SC2086
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --error-limit 0 --top $1 $2 \
		--blackboxed-module video_freak --blackboxed-module sn76489_audio_nl --blackboxed-module ym2149_audio_nl $(cat "$O/defs") -I$O -I. -Ide25 -Isys/de25 -Isys \
		$O/boxes.sv $O/stubs.sv $(echo $3)" -p 'proc; check; opt_clean; tee -a '"$O"'/latches select -list t:$dlatch t:$adlatch' > "$O/check.$1.log" 2>&1 || true
	grep -q '^Found and reported [0-9]* problems' "$O/check.$1.log" || { echo "yosys check of $1 did not run"; grep -a -m9 'ERROR' "$O/check.$1.log"; }
	cat "$O/check.$1.log" >> "$O/check.log"
}
# judge DIR: the core's files, with copies in DIR in their place; prints what is wrong, and nothing is a pass
judge() {
	fl=; for f in $(cat "$O/files"); do [ ! -f "$1/${f##*/}" ] || f=$1/${f##*/}; fl="$fl $f"; done
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PINCONNECTEMPTY $(cat "$O/defs") -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top \
		$HOST "$O/stubs.sv" $fl "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/sn76489_audio.v" "$O/ym2149_audio.v" > "$O/lint.log" 2>&1 || true
	grep -q '^%Warning' "$O/lint.log" || echo "verilator said nothing"
	grep '^%Error' "$O/lint.log" | head -20 || :
	# numstick.sv's scratch variables are set before each use; yosys shows below that no latch is left of them
	grep '^%Warning-\(IMPLICIT\|PINNOTFOUND\|UNDRIVEN\|MULTIDRIVEN\|LATCH\|COMBDLY\|SELRANGE\|PINMISSING\|UNOPTFLAT\|INITIALDLY\)' "$O/lint.log" | own |
		grep -v "$OPEN\|$OPEN2\|LATCH: rtl/numstick\.sv:.*numstick\.draw_overlay\." || :
	# lost bits; a vector tested for not-zero loses none
	grep '^%Warning-WIDTH' "$O/lint.log" | own | grep 'WIDTHTRUNC\|Output port' | grep -v 'Logical operator' | while IFS= read -r m; do
		f=$(echo "$m" | cut -d: -f2 | tr -d ' '); l=$(echo "$m" | cut -d: -f3); for d in . "$O" "$1"; do [ ! -f "$d/$f" ] || g=$d/$f; done
		t=$(sed -n "${l}p" "$g" | tr '\t' ' '); printf '%s %s\n' "$(basename "$f")" "$t" | grep -q "$WIDE" || printf '%s | %s\n' "$m" "$t"
	done
	# slang reads the Verilog as IEEE 1800 does: a name before its declaration, or two drivers, is an error; sys/ is the framework's own matter
	# shellcheck disable=SC2046,SC2086
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top de25_top $(cat "$O/defs") -I$O -I. -Ide25 \
		-Isys/de25 -Isys $HOST $O/boxes.sv $O/stubs.sv $(echo $fl) $O/ascal_wrap.sv" > "$O/slang.log" 2>&1 || true
	grep -q "sys/hps_io.sv.*before its declaration" "$O/slang.log" || echo "slang did not reach the core"
	grep -a ' ERROR: ' "$O/slang.log" | own | grep -v "^ERROR: Design elaboration failed" || :
	# runs of their own find what neither reports: a net with no driver, or with two, a loop, a latch. `emu`, then the CPU's
	# core. Boxes: video_freak, whose mixed assignments this front end refuses, and the Z80's bus wrapper t80sv_T80pa, on
	# which it aborts (an internal error; the two above have read both)
	: > "$O/latches"; : > "$O/check.log"
	drivers emu "--blackboxed-module t80sv_T80pa" "$(echo $fl | tr ' ' '\n' | grep -v 'de25_top.sv\|sys_top' | tr '\n' ' ')"
	drivers t80sv_core "" rtl/t80sv/t80sv_all.sv
	grep -a '^Warning: \(Wire\|multiple\|found logic loop\|Drivers\)' "$O/check.log" | grep -v 'drivers for a5_tdp[^ ]*\.\\i \[' | sort -u || : # a5_tdp's loop variable, used by two always blocks
	sed 's/^/latch: /' "$O/latches"
}
for e in sn76489_audio ym2149_audio; do sed -n "/^module ${e}_nl/,/);\$/p" "$O/$e.v"; echo endmodule; done > "$O/boxes.sv"
mkdir -p "$O/m0"; r=$(judge "$O/m0")
echo "verilator -Wall: $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors; slang: $(grep -c ' ERROR: .*before its declaration' "$O/slang.log" || :) forward references, all in sys/ unless listed; yosys: $(grep '^Found and reported' "$O/check.log" | tr '\n' ' ' || :)"
if [ -n "$r" ]; then echo "$r" | head -60; echo "FAILED: adam_lint"; exit 1; fi
n=0; fail=0
while IFS='~' read -r name file want expr; do
	n=$((n + 1)); rm -rf "$O/m$n"; mkdir -p "$O/m$n"; sed "$expr" "$file" > "$O/m$n/${file##*/}"
	if cmp -s "$file" "$O/m$n/${file##*/}"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	judge "$O/m$n" > "$O/m$n/said"
	if r=$(grep -m1 "$want" "$O/m$n/said"); then echo "ok   fault $name: $(printf '%s\n' "$r" | sed "s#$O/##" | cut -c1-150)"
	else echo "FAIL fault $name: not reported as '$want'"; head -3 "$O/m$n/said"; fail=1; fi
done <<'F'
implicit_net~ColecoAdam.sv~IMPLICIT.*exp_ready~s/^wire        exp_ready;//
late_declaration~ColecoAdam.sv~forced_scandoubler.*before its declaration~s/^wire        forced_scandoubler;//;s/^wire  \[1:0\] buttons;/&\nwire forced_scandoubler;/
undriven~ColecoAdam.sv~Wire emu.*eos_a.*no driver~s/^assign eos_a\[13\] = 1'b0;//
two_drivers~ColecoAdam.sv~multiple.*scale~s/^assign scale = status\[9:7\];/&\nassign scale = {2'b0, status[12]};/
narrow_port~ColecoAdam.sv~WIDTH.*writer_a~s/^wire \[14:0\] writer_a;/wire [12:0] writer_a;/
unknown_pin~ColecoAdam.sv~PINNOTFOUND.*ch1_redy~s/\.ch1_ready(/.ch1_redy(/
open_input~ColecoAdam.sv~PINMISSING.*exp_wait_n_i~s/\.exp_wait_n_i(exp_wait_n),//
latch~rtl/cv_expander.sv~LATCH.*banks_v~s/^      default:   banks_v = 6'd0;/      default:   ;/
latch_left~rtl/numstick.sv~latch: .*numstick~s/^		out_r = in_r;//
deep_undriven~rtl/cv_addr_dec.sv~UNDRIVEN.*upper_mem~s/^  assign upper_mem = (~reset.*//
F
[ $fail = 0 ] && echo "PASSED: adam_lint${1:+ $1}, $n planted faults seen" || { echo "FAILED: adam_lint"; exit 1; }
