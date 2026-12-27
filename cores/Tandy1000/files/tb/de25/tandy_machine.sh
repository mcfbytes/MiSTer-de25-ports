#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core, emu, runs a program of our own (tandy_machine.py) from its SDRAM: once with the DE10's text and file list,
# once with the DE25's. Every bus cycle, pixel and sound sample must be equal, and the program must find no memory error.
# Arms: four CPU speeds, scan doubler, border. Then planted faults in the DE25's text, which must show. No BIOS is used.
# The host is a stand-in: disks, keyboard and mouse stand still. Needs verilator 5 and GHDL on PATH.
# usage: tb/de25/tandy_machine.sh [MS] [ARM...]   ("F" is the planted faults; default: every arm)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/tandy_machine; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
MS=${1:-200}; [ $# -eq 0 ] || shift; ARMS=${*:-s0 s1 s2 s3 sd border F}
for t in verilator ghdl; do command -v $t >/dev/null || { echo "tandy_machine.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -I tb/de25/tandy_machine.py "$O/rom.hex"
cp rtl/8088/microcode.mem rtl/video/cga.hex rtl/video/hgc.hex rtl/video/splash.hex rtl/common/font0.hex rtl/common/msg_DE25.bin "$O/"
head -8192 rtl/common/msg.bin > "$O/msg.bin"     # its second half is past the end of the memory: an error to Verilator
cmp "$O/msg.bin" "$O/msg_DE25.bin" || { echo "FAILED: tandy_machine, msg_DE25.bin is not msg.bin"; exit 1; }
G="--std=08 -frelaxed -fsynopsys -Wno-hide --workdir=$O"
U=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \.\.\/\([^ ]*\) .*/\1/p' de25/files_de25.qip)
# shellcheck disable=SC2086
{ ghdl -a $G $U && ghdl --synth $G --out=verilog uart_16750; } > "$O/uart_nl.v" 2> "$O/uart.err" ||
	{ cat "$O/uart.err"; echo "FAILED: tandy_machine, uart_16750"; exit 1; }
python3 -I - "$O" <<'PYEOF'
import re, sys, os
sys.path.insert(0, 'tb/de25')
O = sys.argv[1]
s = open(O + '/uart_nl.v').read()
s, n = re.subn(r'(?im)^module\s+\\?uart_16750\b', 'module uart_16750_nl', s, count=1); assert n == 1
# GHDL leaves registers without a start value at X; the FPGA starts them at 0
s = re.sub(r'(?m)^(  reg (?:\[[^]]+\] )?\w+);', r'\1 = 0;', s)
open(O + '/uart_nl.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
hdr = re.search(r'^module uart_16750_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
p = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['`timescale 1ns/1ps', 'module uart_16750 (', ',\n'.join('  %s wire %s %s' % (d, r, n.upper()) for d, r, n in p), ');',
     'uart_16750_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n.upper()) for _, _, n in p), 'endmodule']
T = 'tandy_machine_tb'
w += ['`ifdef MISTER_DE25', '''module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire outclk_4, output wire locked, output wire locked_system);
assign {outclk_0, outclk_1, outclk_2, outclk_3, outclk_4} = {T.c100, T.c50, T.csd, T.c28, T.c57};
assign {locked, locked_system} = {2{T.lock}};
endmodule'''.replace('T.', T + '.'), '`else', '''module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign {outclk_0, outclk_1, locked} = {T.c100, T.c50, T.lock};
endmodule
module pll_system(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3, locked} = {T.c28, T.c57, 1'b0, T.clate, T.lock};
endmodule'''.replace('T.', T + '.'), '`endif']
# the RAM macro's model of the video RAM's bench, whose answer in a write is wrong on purpose
m = re.search(r'^module altera_syncram .*?^endmodule', open('tb/de25/tandy_vram_tb.sv').read(), re.M | re.S)
w.append(m.group(0))
open(O + '/wrap.sv', 'w').write('\n'.join(w) + '\n')

SHARED = ['sys/video_mixer.sv', 'sys/video_freezer.sv', 'sys/gamma_corr.sv', 'sys/scandoubler.v', 'sys/hq2x.sv']
def edit(side, f, s):
    def sub(a, b, n=1):
        nonlocal s
        assert s.count(a) == n, (side, f, a, s.count(a))
        s = s.replace(a, b)
    if f == 'Tandy1000.sv':
        # 5 ms in place of one second before a machine without the boot picture starts
        sub("SPLASH_BOOT_WAIT = 24'd14318000", "SPLASH_BOOT_WAIT = 24'd71590")
        if side == 'de10':              # what Quartus 17 reads leniently and Verilator does not
            sub("HSync_del = 1'b11", "HSync_del = 2'b01"); sub("HSync_del_hgc = 1'b11", "HSync_del_hgc = 2'b01")
            sub('\t wire HBlank_VGA;', '\t logic HBlank_VGA;')
            sub('output [12:0] VIDEO_AR', 'output reg [12:0] VIDEO_AR', 2)
    if side == 'de10' and f.endswith('cga_pixel.sv'): sub('    output[3:0] video\n', '    output logic [3:0] video\n')
    if side == 'de10' and f.endswith('/RAM.sv'):    # one register for Quartus, a race with its readers here
        sub('        state = IDLE;', '        state <= IDLE;'); sub('        state = next_state;', '        state <= next_state;')
    return s
def qip(path, seen=None):
    out, base = [], os.path.dirname(path)
    for l in open(path):
        m = re.match(r'\s*set_global_assignment -name (\w+_FILE)\s+(?:-\w+ \S+ )?(?:\[\s*file join \$::quartus\(qip_path\)\s+"?([^\s"\]]+)"?\s*\]|"?([^\s"]+)"?)', l)
        if not m: continue
        f = os.path.normpath(os.path.join(base, m.group(2)) if m.group(2) else m.group(3))
        if m.group(1) == 'QIP_FILE':
            if 'pll' not in f: out += qip(f)
        elif re.search('VERILOG', m.group(1)): out.append(f)
    return out
sys.path.pop(0)
exec(open('tb/de25/tandy_pair.py').read().split('\nout, side, files')[0])        # resolve()
defs = [d for d in re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', open('Tandy1000_DE25.qsf').read(), re.M) if not d.startswith('MISTER')]
for side in ('de10', 'de25'):
    if side == 'de25':
        # only the RAM forms this core uses: the rest of ram_a5.sv has forms the model does not serve
        fs = [f for f in qip('de25/files_de25.qip') if not f.endswith('/pll.sv')]
    else:
        fs = [f for f in qip('files.qip') if os.path.exists(f)] + SHARED + ['de25/rtl/ram_a5.sv', 'de25/rtl/dpram_a5.sv', 'Tandy1000.sv']
        assert 'rtl/video/vram.v' in fs and 'rtl/common/simple_fifo.v' in fs and any('KFMMC_DRIVE' in f for f in fs), fs
    os.makedirs('%s/%s' % (O, side), exist_ok=True)
    lst = []
    for f in dict.fromkeys(fs):
        s = open(f, encoding='latin-1', newline='').read().replace('\r', '')
        # the framework's own files in their DE25 text on both sides: the DE10's has nets this tool reads as 0
        s = resolve(s, side == 'de25' or f in SHARED or f.startswith('de25/'), f)
        s = edit(side, f, s)
        c = '%s/%s/%s' % (O, side, f.replace('/', '_'))
        open(c, 'w', encoding='latin-1').write('`timescale 1ns/1ps\n' + s + '\n'); lst.append(c)
    d = defs + (['MISTER_DE25=1'] if side == 'de25' else [])
    open('%s/%s.f' % (O, side), 'w').write('\n'.join(['+define+' + x for x in d] + [O + '/wrap.sv', O + '/uart_nl.v', 'sys/de25/de25_sdram_clk.sv'] + lst) + '\n')
    print('%s: %d files of the core' % (side, len(lst)))
PYEOF
I=$(sed -n 's/^set_global_assignment -name SEARCH_PATH \(.*\)/-I\1/p' Tandy1000_DE25.qsf | tr '\n' ' ')
mk() { # DIR LIST
	# shellcheck disable=SC2086
	verilator --binary --timing -j 4 -O3 --no-assert --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN $I -I"$O" -I. \
		--top-module tandy_machine_tb -Mdir "$1" -o tb tb/de25/tandy_machine_tb.sv -f "$2" > "$1.log" 2>&1
}
for s in de10 de25; do mk "$O/b_$s" "$O/$s.f" & eval "p_$s=\$!"; done
# shellcheck disable=SC2154
wait "$p_de10" || { grep -A3 '%Error' "$O/b_de10.log" | head -40; echo "FAILED: tandy_machine, the DE10's text does not build"; exit 1; }
# shellcheck disable=SC2154
wait "$p_de25" || { grep -A3 '%Error' "$O/b_de25.log" | head -40; echo "FAILED: tandy_machine, the DE25's text does not build"; exit 1; }
menu() { # ARM: the 64 bits of the menu
	case $1 in
	s0) echo 0 ;;
	s1) echo 20000 ;;
	s2) echo 40000 ;;
	s3) echo 60000 ;;
	sd) echo 40004 ;;               # scan doubler with "CRT 25%"
	border) echo 20040000 ;;
	esac
}
run() { ( cd "$O" && "./$1/tb" "+ms=$3" "+menu=$(menu "$2")" ${TRACE:+"+trace=$TRACE"} ) > "$O/$1.$2.out" 2>&1 || :; }
f=0
for a in $ARMS; do case $a in F) ;; *) for s in de10 de25; do run "b_$s" "$a" "$MS" & done;; esac; done; wait
for a in $ARMS; do
	[ "$a" = F ] && continue
	for s in de10 de25; do grep -E '^(S|OK|BAD|[0-9]+ (ms|frames)|the program)' "$O/b_$s.$a.out" > "$O/$s.$a" || :; done
	tail -3 "$O/de25.$a" | sed "s/^/$a: /"
	if ! grep -q '^OK$' "$O/de25.$a" || ! grep -q '^OK$' "$O/de10.$a"; then f=1; echo "FAIL $a: a run is not OK"; tail -3 "$O/de10.$a" | sed "s/^/$a, DE10: /"; fi
	if cmp -s "$O/de10.$a" "$O/de25.$a"; then echo "ok   $a: $(grep -c '^S' "$O/de25.$a") sums equal, times included"
	else f=1; echo "FAIL $a: the texts differ"; diff "$O/de10.$a" "$O/de25.$a" | head -${DIFF:-12}; fi
done
fault() { # NAME FILE SED LINE-THAT-MUST-DIFFER
	d=$O/f_$1; mkdir -p "$d"; g=$O/de25/$2
	sed "$3" "$g" > "$d/$2"
	if cmp -s "$d/$2" "$g"; then echo "FAIL fault $1 did not apply"; return; fi
	sed "s#^$g\$#$d/$2#" "$O/de25.f" > "$d.f"; grep -qxF "$d/$2" "$d.f" || { echo "FAIL fault $1: the copy is not in the list"; return; }
	mk "$O/x_$1" "$d.f" || { echo "FAIL fault $1 does not build"; return; }
	run "x_$1" s2 70; run "x_$1" s2 70
	if diff "$O/ref70" "$O/x_$1.s2.out" | grep -qE "^[<>] ($4)"; then echo "ok   fault caught: $1: $(diff "$O/ref70" "$O/x_$1.s2.out" | grep -m1 -E "^[<>] ($4)" | cut -c1-100)"
	else echo "FAIL fault $1 not caught"; fi
}
case " $ARMS " in *" F "*)
	run b_de25 s2 70; cp "$O/b_de25.s2.out" "$O/ref70"
	fault wait_states rtl_KFPC-XT_HDL_RAM.sv "s/read_wait_count     <= ram_read_wait_cycle;/read_wait_count     <= 2'd2;/" 'S bus|the program' > "$O/f1" &
	fault opl_enable rtl_KFPC-XT_HDL_Peripherals.sv "s/28'd3579545/28'd3579000/" 'S sound' > "$O/f2" &
	fault wave_select rtl_sound_jtopl_hdl_jtopl_csr.v "s/regop_in\[33:32\] = up_wav_I ? din\[1:0\]/regop_in[33:32] = up_wav_I ? 2'd0/" 'S sound' > "$O/f3" &
	fault ems_page rtl_KFPC-XT_HDL_Peripherals.sv 's/map_ems\[ems_access_address\] <= write_map_ems_data;/map_ems[ems_access_address] <= 7'"'"'(write_map_ems_data \& 8'"'"'hEF);/' 'S bus|the program' > "$O/f4" &
	wait
	fault video_ram de25_rtl_vram.sv 's/we = ena & wea/we = wea/' 'S (bus|picture)' > "$O/f5" &
	fault blanking Tandy1000.sv 's/HBlank_VGA = HBlank_del\[5\];/HBlank_VGA = HBlank_del[8];/' 'S picture' > "$O/f6" &
	fault vsync rtl_video_UM6845R.v 's/hs_next & ~HSYNC/~hs_next \& HSYNC/' 'S picture' > "$O/f7" &
	wait
	cat "$O"/f[1-7]; ! grep -q FAIL "$O"/f[1-7] || f=1 ;;
esac
[ $f = 0 ] && echo "PASSED: tandy_machine ($MS ms, $ARMS)" || { echo "FAILED: tandy_machine"; exit 1; }
