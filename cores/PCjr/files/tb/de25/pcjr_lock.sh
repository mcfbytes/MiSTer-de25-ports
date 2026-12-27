#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# All of `emu`, upstream's text and the DE25's, each running the program of pcjr_lock_prog.py on the same inputs: running sums
# of the CPU's bus, the SDRAM pins, sound and serial lines, and every pixel, printed every 65536 clocks, must be equal, first
# through a download and OSD changes, then through the boot picture. Then planted faults, which must differ.
# Three copies differ from upstream's files: KFSDRAM.sv sends the DE25's eight start-up refreshes; both sides use
# the DE25 form of sys/'s video files (verilator misreads the other); both clear 512 words of cartridge memory, not 98304.
# Needs verilator 5 and GHDL on PATH. usage: tb/de25/pcjr_lock.sh [CLOCKS]   env: FAULTS=0 leaves the faults out
set -eu
cd "$(dirname "$0")/../.."; R=$PWD
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_lock; rm -rf "$O"; mkdir -p "$O/run"; O=$(cd "$O" && pwd)
for t in verilator ghdl; do command -v $t >/dev/null || { echo "pcjr_lock.sh: needs $t" >&2; exit 2; }; done
N=${1:-12000000}
G="--std=08 -frelaxed -fsynopsys -Wno-hide --workdir=$O"
U=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \.\.\/\([^ ]*\) .*/\1/p' de25/files_de25.qip)
# shellcheck disable=SC2086
ghdl -a $G $U
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog uart_16750 > "$O/uart_nl.v" 2> "$O/uart.err" || { cat "$O/uart.err"; echo "FAILED: pcjr_lock, uart_16750"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I tb/de25/pcjr_lock_prog.py "$O/run/prog.hex"
cp rtl/8088/microcode.mem rtl/video/cga.hex rtl/video/splash.hex rtl/common/font0.hex "$O/run/"
head -n 8192 rtl/common/msg.bin > "$O/run/msg.bin"      # the file is twice the memory's size, which stops verilator
[ ! -f credits/msg.hex ] || cp credits/msg.hex "$O/run/"
python3 -I - "$O" <<'PYEOF'
import os, re, sys
O = sys.argv[1]
def sub(s, a, b, k, why):
    s, n = re.subn(a, b, s, flags=re.M)
    assert n == k, (why, n)
    return s
# uart_16750 in rtl/uart's port spelling, as in pcjr_elab.sh; registers start at 0, as in the FPGA
s = open(O + '/uart_nl.v').read()
s = sub(s, r'(?i)^module\s+\\?uart_16750\b', 'module uart_16750_nl', 1, 'uart')
s = re.sub(r'(?m)^(\s*reg (?:\[[^]]+\] )?\w+);', r'\1 = 0;', s)
open(O + '/uart_nl.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
h = re.search(r'^module uart_16750_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
p = [(m[1], m[2] or '', m[3]) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', h)]
st = 'module uart_16750 (' + ', '.join('%s wire %s %s' % (d, r, n.upper()) for d, r, n in p) + ');\n  uart_16750_nl nl(' + \
     ', '.join('.%s(%s)' % (n, n.upper()) for _, _, n in p) + ');\nendmodule\n'
# hps_io: sys/hps_io.sv's own port list over the bench's values
s = open('sys/hps_io.sv').read()
h = re.search(r'^module hps_io #\(.*?^\);\n', s, re.M | re.S).group(0)
given = {'status': 'h_status', 'ioctl_download': 'h_down', 'ioctl_wr': 'h_wr', 'ioctl_index': 'h_index', 'ioctl_addr': 'h_addr',
         'ioctl_dout': 'h_data', 'ps2_kbd_clk_out': 'h_kclk', 'ps2_kbd_data_out': 'h_kdat', 'joystick_0': 'h_joy0', 'joystick_1': 'h_joy1',
         'joystick_l_analog_0': 'h_ja0', 'joystick_l_analog_1': 'h_ja1', 'ps2_mouse_clk_out': "1'b1", 'ps2_mouse_data_out': "1'b1"}
outs = re.findall(r'^\s*output\s+(?:reg|wire|logic)?\s*(?:\[[^]]*\]\s*)?(\w+)', re.sub(r'//.*', '', h), re.M)
assert not set(given) - set(outs), set(given) - set(outs)
h = re.sub(r'(output\s+)(?:reg|wire)?(\s*(?:\[[^]]*\])?\s*\w+)(\s*=\s*[^,\n]+)?', r'\1wire \2', h)
# the lists' local parameters stand below the header
loc = '\n'.join(re.findall(r'^localparam (?:DW|AW|VD)\b.*$', s, re.M))
st += h + loc + '\n'
for n in outs: st += 'assign %s = %s;\n' % (n, ('pcjr_lock_tb.' + given[n] if given.get(n, '1')[0] == 'h' else given[n]) if n in given else "'0")
st += '''`ifdef MISTER_DE25
assign gamma_bus[20:0] = {pcjr_lock_tb.c50, pcjr_lock_tb.h_gen, pcjr_lock_tb.h_gwr, pcjr_lock_tb.h_ga, ~pcjr_lock_tb.h_ga[7:0]};
`endif
assign EXT_BUS[35:33] = 3'd0;
assign EXT_BUS[31:16] = 16'd0;
endmodule
'''
open(O + '/stubs.sv', 'w').write('`timescale 1ps/1ps\n' + st + '''`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign outclk_0 = pcjr_lock_tb.c100, outclk_1 = pcjr_lock_tb.c50, outclk_2 = pcjr_lock_tb.c50, locked = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = pcjr_lock_tb.c28, outclk_1 = pcjr_lock_tb.c57, locked = ~rst;
endmodule
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
// Altera's RAM macro as pcjr_vram_tb.sv has it: a read while writing is undefined, so wrong here
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 1, width_b = 1, widthad_b = 1,
	numwords_b = 1, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "") (input wire clock0, input wire clock1,
	input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a, output reg [width_a-1:0] q_a,
	input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] m [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) m[address_a] <= data_a;
	q_a <= wren_a ? ~data_a : m[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : g always @(posedge clock1) q_b <= m[address_b]; end endgenerate
endmodule
`else
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = pcjr_lock_tb.c100, outclk_1 = pcjr_lock_tb.c50, locked = pcjr_lock_tb.locked;
endmodule
module pll_system(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire outclk_3,
	output wire locked);
assign outclk_0 = pcjr_lock_tb.c28, outclk_1 = pcjr_lock_tb.c57, outclk_2 = 1'b0, outclk_3 = pcjr_lock_tb.c57q, locked = pcjr_lock_tb.locked;
endmodule
`endif
''')
files = []
for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+) \]', open('de25/files_de25.qip').read(), re.M):
    files.append(re.sub(r'^de25/\.\./', '', 'de25/' + m.group(1)))
assert 'PCjr.sv' in files
vid = [f for f in files if f.startswith('sys/')]
core = [f for f in files if not f.startswith('sys/')]
for side in ('de10', 'de25'):
    d = '%s/%s' % (O, side); os.makedirs(d); lst = []
    text = '`ifndef MISTER_DE25\n`define MISTER_DE25 1\n`define PCJR_UNDO 1\n`endif\n' + \
        ''.join(open(f).read() + '\n' for f in vid) + '`ifdef PCJR_UNDO\n`undef MISTER_DE25\n`endif\n'
    open(d + '/sysvid.sv', 'w').write(text); lst.append(d + '/sysvid.sv')
    own = {'de25/rtl/vram.sv': 'rtl/video/vram.v', 'de25/rtl/simple_fifo_a5.v': 'rtl/common/simple_fifo.v', 'de25/rtl/pll.sv': None, 'de25/rtl/ram_a5.sv': None}
    for f in core:
        if side == 'de10' and f in own:
            f = own[f]
            if not f: continue
        s = open(f, encoding='latin-1').read()
        name = os.path.basename(f)
        if name == 'PCjr.sv':
            s = sub(s, r"17'h18000; // 192KB / 2 bytes", "17'h00200;", 1, 'clear')
            if side == 'de10':
                s = sub(s, r'^(\s*)wire HBlank_VGA;', r'\1logic HBlank_VGA;', 1, 'HBlank_VGA')
                s = sub(s, r"(reg \[1:0\] HSync_del\w*) = 1'b11;", r"\1 = 2'b01;", 2, 'HSync_del')
        if side == 'de10':
            # Quartus 17 reads each file by itself and takes a net written in a process; verilator does neither
            s = re.sub(r'^\s*`include "KF82(37|59)_Common_Package\.svh"', '', s, flags=re.M)
            if name == 'cga_pixel.sv': s = sub(s, r'^    output\[3:0\] video$', '    output logic [3:0] video', 1, name)
            # its state register is set with "=": see pcjr_sdram.sh
            if name == 'RAM.sv': s = sub(s, r'^(\s*state) = (IDLE|next_state);', r'\1 <= \2;', 2, name)
            if name == 'KFSDRAM.sv':
                # the DE25's arm of the two blocks of INIT_CBR_2: the length and the refreshes
                s, n = re.subn(r"^( *INIT_CBR_2: begin\n(?:(?! *MRS: begin)[^\n]*\n)*?)`ifdef MISTER_DE25\n(.*?)`else\n.*?`endif\n", r"\1\2", s, flags=re.S | re.M)
                assert n == 2 and s.count('state_counter[2:0]') == 3, (name, n)
        open(d + '/' + name, 'w', encoding='latin-1').write(s); lst.append(d + '/' + name)
    p = open('sys/emu_ports.vh').read()
    if side == 'de10': p = sub(p, r'^output( \[12:0\] VIDEO_AR[XY],)', r'output reg\1', 2, 'emu_ports')
    os.makedirs(d + '/sys'); open(d + '/sys/emu_ports.vh', 'w').write(p)
    lst.sort(key=lambda f: not f.endswith('.svh'))
    open(d + '/files', 'w').write('\n'.join([O + '/uart_nl.v', O + '/stubs.sv'] + lst) + '\n')
PYEOF
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(MISTER_DE25[A-Z0-9_]*=[0-9]*\)"/-D\1/p' PCjr_DE25.qsf | tr '\n' ' ')
K=rtl/KFPC-XT/HDL
mk() { # DIR TEXT-DIR MACROS
	# shellcheck disable=SC2086
	verilator --binary --timing -j 4 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-PROCASSWIRE -Wno-PINMISSING \
		$3 -I"$2" -I"$O" -I$K/KF8237/HDL -I$K/KF8253/HDL -I$K/KF8255/HDL -I$K/KF8259/HDL --top-module pcjr_lock_tb \
		-Mdir "$1" -o tb tb/de25/pcjr_lock_tb.sv -f "$2/files" > "$1.log" 2>&1
}
sim() { (cd "$O/run" && "$1/tb" +n="$3" $4 2>&1) | grep -vE '^- |finish' > "$2" || :; }
f=0
for s in de10 de25; do
	m=; [ $s = de10 ] || m=$D
	mk "$O/b_$s" "$O/$s" "$m" || { grep -A3 '%Error' "$O/b_$s.log" | head -40; echo "FAILED: pcjr_lock, $s does not build"; exit 1; }
done
arm() { # NAME CLOCKS ARGS: both texts, equal and with enough done
	sim "$O/b_de10" "$O/$1.de10" "$2" "$3" & sim "$O/b_de25" "$O/$1.de25" "$2" "$3"; wait
	grep -vE '^[STP] ' "$O/$1.de25" || :
	if cmp -s "$O/$1.de10" "$O/$1.de25" && grep -q '^DONE$' "$O/$1.de25"; then echo "ok   $1: $(grep -c '^S ' "$O/$1.de25") sums equal"
	else echo "FAIL $1"; diff "$O/$1.de10" "$O/$1.de25" | head -12 || :; f=1; fi
}
arm program "$N" ""
arm splash 2500000 "+splash=1"
fault() { # NAME FILE SUM SED: the edited DE25 text must build, run and part from upstream's, in the sum it reaches
	mkdir -p "$O/f_$1"; cp -r "$O/de25/." "$O/f_$1/"; sed "$4" "$O/de25/$2" > "$O/f_$1/$2"
	if cmp -s "$O/de25/$2" "$O/f_$1/$2"; then echo "FAIL fault $1 did not apply"; return; fi
	sed -i "s#$O/de25/#$O/f_$1/#" "$O/f_$1/files"
	mk "$O/fb_$1" "$O/f_$1" "$D" || { echo "FAIL fault $1 does not build"; return; }
	sim "$O/fb_$1" "$O/f_$1.out" "$N" ""
	i=0; for w in cpu ram out pic; do i=$((i+2))
		[ "$w" = "$3" ] || continue
		sed -n 's/^S //p' "$O/f_$1.out" | cut -d' ' -f1,$((i+1)) > "$O/f_$1.a"; sed -n 's/^S //p' "$O/program.de10" | cut -d' ' -f1,$((i+1)) > "$O/f_$1.b"
	done
	x=$(diff "$O/f_$1.a" "$O/f_$1.b" | sed -n 's/^< \([0-9]*\) .*/\1/p' | head -1)
	if [ -s "$O/f_$1.a" ] && [ -n "$x" ]; then echo "ok   fault caught: $1, $3 differs from sum $x on"; else echo "FAIL fault $1 not caught"; fi
}
if [ $f = 0 ] && [ "${FAULTS:-1}" = 1 ]; then     # a fault proves nothing where the unchanged text fails
	fault border PCjr.sv pic 's/HSync_del\[0\], HSync_next}/HSync_del[0], HSync}/' > "$O/f1" &
	fault gamma_with_doubler PCjr.sv pic 's/gamma_bus\[19\] & ~cga_scandouble_en/gamma_bus[19]/' > "$O/f2" &
	fault ram_size PCjr.sv cpu 's/if (reset_wire) ram_size <= /if (0) ram_size <= /' > "$O/f3" &
	wait
	fault video_stage PCjr.sv pic 's/^    assign {LHBL_cga_src, LVBL_cga_src, CE_PIXEL_cga_src} = .*/    reg hb1; always @(posedge clk_57_272) hb1 <= LHBL; assign {LHBL_cga_src, LVBL_cga_src, CE_PIXEL_cga_src} = {hb1, LVBL, CE_PIXEL_cga};/' > "$O/f4" &
	fault sound_clamp PCjr.sv out 's/{tmp_l\[16\], {15{tmp_l\[15\]}}}/{tmp_l[15], {15{tmp_l[15]}}}/; s/tmp_l <= tandy_snd + spk_mix/tmp_l <= tandy_snd + (spk_mix << 1)/' > "$O/f5" &
	fault sound_enable Peripherals.sv out 's/sum_opl2 = sum_opl2 + 28.d3579545/sum_opl2 = sum_opl2 + 28'"'"'d3580000/' > "$O/f6" &
	wait
	cat "$O"/f[1-6]; ! cat "$O"/f[1-6] | grep -q '^FAIL' || f=1
fi
[ $f = 0 ] && echo "PASSED: pcjr_lock" || { echo "FAILED: pcjr_lock"; exit 1; }
