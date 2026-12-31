#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The disks of the whole core over ring 1 of the OCRAM mailbox (MISTER_OCRAM_IDE) against the serial link: pcxt_disk_tb.sv
# around emu with PCXT_DE25.qsf's macros, a guest of our own (pcxt_disk.S) that copies and compares sectors. What must hold:
#   same     lane, an older Main's session and no session: the same words read and written, the same order of interrupts and
#            requests, the same images, at two CPU speeds, two paces of the RAM; the menu's and picture's messages beside them
#   wait     the host answers a write only after 300 ms (the card), hard disk one sector, floppy, a block of four: nothing lost, nothing twice
#   cut      a record that does not play for 20 ms ends the session, at data, at registers, in a floppy sector: a new start on the link
#   fix      the same with a host that goes on in the machine as it stands: the block again on the link. Not what Main does
#   reset    the machine's reset in a record; the guest's own reset of the drive while its data comes
#   load     a file on the link between two acts of one block; a file while F12 has paused the machine
#   F        planted faults, each in its own run of one build with switches; each must be caught. And the margin of gap 4
#   stack    a block's records and its task file in ring 1 together, blocks of 1, 4 and 16, resets with records standing; two faults
#   gap      a second command whose registers are written before the old answer and whose command comes after it (races 11, 12)
#   race     the drive's reset, or a second command under BSY, before the old task file, or between the poll and the read of the registers
#   guard    MISTER_OCRAM_IDE without what it needs must not elaborate
# No BIOS, no image of anybody's. usage: tb/de25/pcxt_disk.sh [build|ARM...]   default: build and every arm. env: DE25_TB_OUT, JOBS (2), CHECK=1 (read the last runs again)
# needs verilator 5, ghdl, as and ld (x86)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxt_disk; ARMS=${*:-build same wait cut fix reset load F stack race gap guard}
has() { case " $ARMS " in *" $1 "*) ;; *) return 1 ;; esac; }
if has build; then
for t in verilator ghdl as ld; do command -v $t >/dev/null || { echo "pcxt_disk.sh: needs $t" >&2; exit 2; }; done
rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
as --32 tb/de25/pcxt_disk.S -o "$O/p.o" 2> "$O/as.log" || { cat "$O/as.log"; exit 1; }
ld -m elf_i386 -Ttext 0 --oformat binary -e 0 "$O/p.o" -o "$O/p.bin"
mkdir -p "$O/d" "$O/c" "$O/s"
for x in 1 16; do mkdir -p "$O/m$x"; as --32 --defsym MB=$x tb/de25/pcxt_disk.S -o "$O/p$x.o"; ld -m elf_i386 -Ttext 0 --oformat binary -e 0 "$O/p$x.o" -o "$O/p$x.bin"
	python3 -I tb/de25/pcxt_disk.py many "$O/p$x.bin" "$O/m$x/rom.hex"; done
mkdir -p "$O/s16"; python3 -I tb/de25/pcxt_disk.py srst16 "$O/p16.bin" "$O/s16/rom.hex"
for x in 6 7 8 9 10 11 12; do mkdir -p "$O/race$x"; python3 -I tb/de25/pcxt_disk.py race$x "$O/p.bin" "$O/race$x/rom.hex"; done
python3 -I tb/de25/pcxt_disk.py rom "$O/p.bin" "$O/d/rom.hex"; python3 -I tb/de25/pcxt_disk.py short "$O/p.bin" "$O/c/rom.hex"; python3 -I tb/de25/pcxt_disk.py srst "$O/p.bin" "$O/s/rom.hex"
python3 -I tb/de25/pcxt_disk.py images "$O/d"; cp "$O/d/hd.hex" "$O/d/fd.hex" "$O/s/"; for x in c m1 m16 s16 race6 race7 race8 race9 race10 race11 race12; do cp "$O/d/hd.hex" "$O/d/fd.hex" "$O/$x/"; done
cp rtl/8088/mcl86_ucode.mem rtl/video/splash_320x200.hex rtl/video/cga.hex rtl/video/hgc.hex rtl/common/font0.hex "$O/"
head -n 8192 rtl/common/msg.bin > "$O/msg.bin"      # the file is twice the memory; the simulator refuses the rest
G="--std=08 -frelaxed -fsynopsys -Wno-hide --workdir=$O"
U=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*qip_path) \.\.\/\([^ ]*\) .*/\1/p' de25/files_de25.qip)
# shellcheck disable=SC2086
{ ghdl -a $G $U && ghdl --synth $G --out=verilog uart_16750; } > "$O/uart_nl.v" 2> "$O/uart.err" ||
	{ cat "$O/uart.err"; echo "FAILED: pcxt_disk, uart_16750"; exit 1; }
python3 -I - "$O" <<'PYEOF'
import os, re, sys
O, T = sys.argv[1], 'pcxt_disk_tb'
s = open(O + '/uart_nl.v').read()
s, n = re.subn(r'(?im)^module\s+\\?uart_16750\b', 'module uart_16750_nl', s, count=1); assert n == 1
s = re.sub(r'(?m)^(  reg (?:\[[^]]+\] )?\w+);', r'\1 = 0;', s)      # registers GHDL leaves at X start at 0
open(O + '/uart_nl.v', 'w').write('`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
hdr = re.search(r'^module uart_16750_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
p = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['`timescale 1ns/1ps', 'module uart_16750 #(parameter RX_MIDSTOP = 0) (', ',\n'.join('  %s wire %s %s' % (d, r, n.upper()) for d, r, n in p), ');',
     'uart_16750_nl nl(%s);' % ', '.join('.%s(%s)' % (n, n.upper()) for _, _, n in p), 'endmodule',
     '''module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire outclk_4, output wire outclk_5, output wire locked, output wire locked_system);
assign {outclk_0, outclk_1, outclk_2, outclk_3, outclk_4, outclk_5} = {T.c100, T.c50, T.c28, T.c57, T.c114, T.csd};
assign {locked, locked_system} = {2{T.lock}};
endmodule'''.replace('T.', T + '.')]
open(O + '/wrap.sv', 'w').write('\n'.join(w) + '\n')
def qip(path):
    out, base = [], os.path.dirname(path)
    for l in open(path):
        m = re.match(r'\s*set_global_assignment -name (\w+_FILE)\s+(?:-\w+ \S+ )?(?:\[\s*file join \$::quartus\(qip_path\)\s+"?([^\s"\]]+)"?\s*\]|"?([^\s"]+)"?)', l)
        if not m: continue
        f = os.path.normpath(os.path.join(base, m.group(2)) if m.group(2) else m.group(3))
        if m.group(1) == 'QIP_FILE': out += qip(f) if 'pll' not in f else []
        elif 'VERILOG' in m.group(1): out.append(f)
    return out
core = [f for f in qip('de25/files_de25.qip') if not f.endswith('/pll.sv')]
fw = ['sys/' + f for f in '''hps_io.sv lw_cdc.sv lw_lane.sv hps_ocram_master.sv ocram_axi.sv ocram_arb.sv ocram_evt_wr.sv hps_ocram_rx.sv
    ocram_xing.sv ocram_ring_rd.sv ocram_bind.sv ocram_mnt_wr.sv ocram_osd_wr.sv ocram_blk_req.sv'''.split()] + ['sys/de25/de25_sdram_clk.sv']
FLT = T + '.flt'
# the bench's own hooks, in both builds; then the planted faults, which FLT switches on in the second one
HOOK = {'PCXT.sv': [("SPLASH_BOOT_WAIT = 24'd14318000", "SPLASH_BOOT_WAIT = 24'd71590"),
                         ('wire reset_wire = RESET | status[0]', 'wire reset_wire = RESET | %s.hwreset | status[0]' % T)]}
FAULT = {
 'sys/lw_lane.sv': [("ps == S_ACK && !l_wait && cnt == GAP - 3'd1", "ps == S_ACK && !l_wait && cnt == ((FLT == 1) ? 3'd0 : (FLT == 9) ? 3'd1 : GAP - 3'd1)")],
 'rtl/hps_ext.v': [("'h61: if(byte_cnt >= 3) begin", "'h61: if(byte_cnt >= ((FLT == 2) ? 2 : 3)) begin")],
 'rtl/common/ide.v': [("= request == 3'b101 && ~seen", "= FLT != 33 && request == 3'b101 && ~seen"),
                      ("own <= 0;\n\telse if(io_wr && io_address != 0", "own <= 0;\n\telse if(io_wr && FLT != 34 && io_address != 0"),
                      ("wire       g_vis = ~status[7];", "wire       g_vis = ~status[7] | (FLT == 34);"),
                      ('| rst_now) && mgmt_address < 6)', '| rst_now) && mgmt_address < 6 && FLT != 31)'),
                      ('&& polled)          newer', '&& (polled || FLT == 32)) newer'),
                      ("if(&mgmt_address) mgmt_cnt <= mgmt_cnt + 1'd1;", "if(&mgmt_address) mgmt_cnt <= mgmt_cnt + ((FLT == 3 && mgmt_cnt == 200) ? 2'd2 : 2'd1);"),
                      ("else if(mgmt_write && mgmt_address == 5)            request <= 3'b000;", "else if(mgmt_write && mgmt_address == ((FLT == 4) ? 6 : 5)) request <= 3'b000;")],
 'PCXT.sv': [('(~pause_core || ldr_hold_request)', '(~pause_core || (ldr_hold_request && FLT != 5))')],
 'sys/hps_ocram_master.sv': [('OCRAM_C_CAPS', "((FLT == 7) ? (OCRAM_C_CAPS & ~32'h4000) : OCRAM_C_CAPS)")],
 'platform/mister/sdram_ctrl.sv': [('else if (issue_ref)\n                        cmd_n = CMD_REF;',
                      'else if (issue_ref)\n                        cmd_n = (((FLT == 10) || (FLT == 11 && pcxt_disk_tb.mode == "link")) && pcxt_disk_tb.op == 3) ? CMD_NOP : CMD_REF;')],
 'rtl/common/floppy.v': [("wire fifo_write = mgmt_write && &mgmt_address;", "wire fifo_write = mgmt_write && &mgmt_address && !(FLT == 8 && mgmt_writedata == 16'h005A);")],
}
for side in ('ok', 'flt'):
    os.makedirs(O + '/' + side); lst = []
    for f in dict.fromkeys(core + fw + ['PCXT.sv']):
        s = open(f, encoding='latin-1', newline='').read().replace('\r', '')
        ed = HOOK.get(f, []) + (FAULT.get(f, []) if side == 'flt' else [])
        code = re.sub(r'//[^\n]*', lambda m: ' ' * len(m.group(0)), s) if f == 'sys/hps_ocram_master.sv' else s
        if ed: s = code
        for a, b in ed:
            assert s.count(a) == 1, (f, a, s.count(a)); s = s.replace(a, b.replace('FLT', FLT))
        c = '%s/%s/%s' % (O, side, f.replace('/', '_')); open(c, 'w', encoding='latin-1').write(s + '\n'); lst.append(c)
    d = [x for x in re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', open('PCXT_DE25.qsf').read(), re.M)]
    open('%s/%s.f' % (O, side), 'w').write('\n'.join(['+define+' + x for x in d] + ['rtl/mem/TESTBENCH/sdram_model.sv', O + '/wrap.sv', O + '/uart_nl.v'] + lst) + '\n')
PYEOF
I=$(sed -n 's/^set_global_assignment -name SEARCH_PATH \(.*\)/-I\1/p' PCXT_DE25.qsf | tr '\n' ' ')
for s in ok flt; do
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --output-split 20000 --output-split-cfuncs 5000 --timescale 1ns/1ps --no-assert --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN $I -I"$O" -I. -Isys \
		--top-module pcxt_disk_tb -Mdir "$O/b_$s" -o tb tb/de25/pcxt_disk_tb.sv -f "$O/$s.f" > "$O/b_$s.log" 2>&1 ||
		{ grep -A4 '%Error' "$O/b_$s.log" | head -40; echo "FAILED: pcxt_disk, $s does not build"; exit 1; }
done
echo "ok   both builds"
fi
O=$(cd "$O" && pwd); f=0
run() { # NAME BUILD DATA PLUSARGS...
	[ -z "${CHECK:-}" ] || return 0; n=$1 b=$2 k=$3; shift 3; rm -rf "$O/r_$n"; mkdir -p "$O/r_$n"
	for x in mcl86_ucode.mem splash_320x200.hex cga.hex hgc.hex font0.hex msg.bin; do ln -s "$O/$x" "$O/r_$n/"; done; ln -s "$O/$k"/*.hex "$O/r_$n/"
	(cd "$O/r_$n" && "$O/b_$b/tb" "$@" > log 2>&1) || :
}
JOBS=${JOBS:-2}; k=0
bg() { run "$@" & k=$((k + 1)); if [ $k -ge "$JOBS" ]; then wait; k=0; fi; }
say() { grep '^N ' "$O/r_$1/log" | sed "s/^N /     $1: /"; }
good() { # NAME [.want's suffix]
	r=$O/r_$1; e=
	grep -qx OK "$r/log" || e="$(grep -m3 '^FAIL' "$r/log" | tr '\n' ';') $(grep ^BAD "$r/log" || tail -1 "$r/log")"
	for i in hd fd; do [ -n "$e" ] || e=$(python3 -I tb/de25/pcxt_disk.py image "$O/d" "$i${2:-}" "$r/$i.out" 2>&1) || :; done
	[ -z "$e" ] && return 0; echo "FAIL $1: $e"; f=1; return 1
}
same() { # NAME REFERENCE: the guest's view
	grep '^L ' "$O/r_$1/log" > "$O/r_$1/L"; grep '^L ' "$O/r_$2/log" > "$O/r_$2/L"
	cmp -s "$O/r_$1/L" "$O/r_$2/L" || { echo "FAIL $1 against $2:"; diff "$O/r_$1/L" "$O/r_$2/L" | head -5; f=1; return 1; }
}
if has same; then
	bg link ok d +MODE=link; bg old ok d +MODE=old; bg lane ok d +MODE=lane; bg lane_ram ok d +MODE=lane +OCLAT=60 +ROUND=3000
	bg lane_fast ok d +MODE=lane +OCLAT=4 +ROUND=20; bg link477 ok d +MODE=link +MENU=80 +WORDCLK=140; bg lane477 ok d +MODE=lane +MENU=80 +WORDCLK=140
	bg link_real ok d +MODE=link +WORDCLK=140; bg lane_real ok d +MODE=lane +WORDCLK=140; wait
	good link && say link
	for a in old lane lane_ram lane_fast link477 lane477 link_real lane_real; do good $a && same $a link && { echo "ok   $a: $(wc -l < "$O/r_$a/L") lines of the guest's view equal the link's, images right"; say $a; }; done
	grep -q '^N 0 disk' "$O/r_old/log" || { echo "FAIL old: records for the disks"; f=1; }
	grep -q '^N [1-9][0-9]* disk' "$O/r_lane/log" || { echo "FAIL lane: no record"; f=1; }
	for a in 477 _real; do python3 -I - "$O/r_link$a/log" "$O/r_lane$a/log" <<'PYEOF'
import sys
t = [[int(l.split()[-1]) for l in open(f) if l.startswith('T op')] for f in sys.argv[1:]]; k = [l.split()[3] for l in open(sys.argv[1]) if l.startswith('T op')]
for c, n in (('(1)', 'hard disk reads'), ('(2)', 'hard disk writes'), ('(3)', 'floppy reads'), ('(4)', 'floppy writes')):
    a, b = (sum(x for x, y in zip(z, k) if y == c) / 50 for z in t); print('     %s: %s: %.0f us on the link, %.0f us with the lane' % (sys.argv[1].split('/')[-2][2:], n, a, b))
PYEOF
	done
fi
if has wait; then
	bg linkc ok c +MODE=link; bg wait_link ok c +MODE=link +ACKWAIT=300 +MS=1400; bg wait_lane ok c +MODE=lane +ACKWAIT=300 +MS=1400; wait
	for a in wait_link wait_lane; do good $a _short && same $a linkc && [ "$(sed -n 's/^N .* \([0-9]*\) ms$/\1/p' "$O/r_$a/log")" -gt 900 ] &&
		echo "ok   $a: three writes answered after 300 ms each, the guest's view equal to the link's without the wait" || { echo "FAIL $a"; f=1; }; say $a; done
fi
if has cut; then
	bg linkc ok c +MODE=link
	# The bench starts the core again by reset, not by configuration, so the floppy's interrupt at power-up may differ: compared from the
	# first hard disk command on. ADDRESS.NTH.WORD: F0FF 1 is the first read's sector, 3 to 7 a read of five; F000 the task files; F2FF a floppy sector's halves
	for x in F0FF.1.1 F0FF.1.3 F0FF.1.4 F0FF.1.131 F0FF.1.259 F0FF.5.100 F0FF.7.258 F000.6.3 F000.6.9 F2FF.1.4 F2FF.2.200; do bg "cut_$x" ok c +MODE=lane +CUT=$x; done; wait
	for x in F0FF.1.1 F0FF.1.3 F0FF.1.4 F0FF.1.131 F0FF.1.259 F0FF.5.100 F0FF.7.258 F000.6.3 F000.6.9 F2FF.1.4 F2FF.2.200; do n=cut_$x
		if ! grep -q 'the session ends' "$O/r_$n/log"; then echo "FAIL $n: no cut"; f=1; continue; fi
		good "$n" _short && { sed '1,/^L restart/d' "$O/r_$n/log" | grep '^L ' | sed -n '/^L req 04/,$p' > "$O/r_$n/L"; grep '^L ' "$O/r_linkc/log" | sed -n '/^L req 04/,$p' > "$O/r_linkc/L"
			[ -s "$O/r_$n/L" ] && cmp -s "$O/r_$n/L" "$O/r_linkc/L" && echo "ok   $n: session ended, core loaded again, all of it right on the link" ||
				{ echo "FAIL $n: the run after the restart is not the link's"; diff "$O/r_$n/L" "$O/r_linkc/L" | head -4; f=1; }; }
	done
fi
if has fix; then
	bg linkc ok c +MODE=link
	for x in F0FF.1.1 F0FF.1.4 F0FF.1.131 F0FF.1.259 F0FF.5.77 F000.6.3 F000.6.6 F000.9.5; do bg "fix_$x" ok c +MODE=lane +AFTER=repair +CUT=$x; done; wait
	for x in F0FF.1.1 F0FF.1.4 F0FF.1.131 F0FF.1.259 F0FF.5.77 F000.6.3 F000.6.6 F000.9.5; do n=fix_$x
		if ! grep -q 'the session ends' "$O/r_$n/log" || grep -q restart "$O/r_$n/log"; then echo "FAIL $n: no cut, or a restart"; f=1; continue; fi
		good "$n" _short && same "$n" linkc && echo "ok   $n: the block again on the link, no word lost or doubled"; done
fi
if has reset; then
	for x in F0FF.1.5 F0FF.1.200 F000.6.4 F000.6.9 F0FF.5.90 F2FF.2.100; do bg "rst_$x" ok c +MODE=lane +RST=$x; done
	bg srst_link ok s +MODE=link; bg srst_lane ok s +MODE=lane; bg srst_slow ok s +MODE=lane +OCLAT=60 +ROUND=2000; bg srst_real ok s +MODE=link +WORDCLK=140; wait
	for x in F0FF.1.5 F0FF.1.200 F000.6.4 F000.6.9 F0FF.5.90 F2FF.2.100; do grep -q 'reset at' "$O/r_rst_$x/log" || { echo "FAIL rst_$x: no reset"; f=1; }; good "rst_$x" _short && echo "ok   rst_$x: a reset in a record, then every operation right"; done
	for x in srst_link srst_lane srst_slow srst_real; do good $x _srst && echo "ok   $x: ten resets of the drive in a read, all data after them right"; done
fi
if has load; then
	for m in lane link; do bg load_$m ok c +MODE=$m +LOADACT=5; bg pause_$m ok c +MODE=$m +PAUSEOP=6; done; wait
	for m in lane link; do for a in load pause; do good ${a}_$m _short && grep -q 'a file loaded' "$O/r_${a}_$m/log" && echo "ok   ${a}_$m:$(sed -n 's/^  \(a file loaded\)/ \1/p' "$O/r_${a}_$m/log")" ||
		{ echo "FAIL ${a}_$m: no file"; f=1; }; done; done
	same load_lane load_link || :
fi
if has F; then
	bg linkc ok c +MODE=link
	bg f0 flt c +MODE=lane; bg f7 flt c +MODE=lane +FLT=7
	for x in 1 9 2 3 4 8 20 21 22; do bg "f$x" flt c +MODE=lane +FLT=$x +MS=300; done; bg f5 flt c +MODE=lane +FLT=5 +PAUSEOP=6 +MS=300; bg f10 flt c +MODE=lane +FLT=10 +MS=300; bg f11 flt c +MODE=lane +FLT=11 +CUT=F0FF.1.1; wait
	good f0 _short && same f0 linkc && echo "ok   the build with switches, none on: as the link"
	good f7 _short && same f7 linkc && grep -q '^N 0 disk' "$O/r_f7/log" && grep -q 'over the link' "$O/r_f7/log" && echo "ok   a core without bit 14: the disks on the link, all right"
	for x in "2 the first word a word early" "3 the buffer's position jumps" "4 the request does not fall with the task file" "5 the pause without its fix" \
		"8 a floppy byte lost" "20 the host polls while a record is unplayed" "21 the task file ahead of its data" "22 the floppy's second record at the wrong address"; do
		n=${x%% *}; if grep -qx OK "$O/r_f$n/log" && python3 -I tb/de25/pcxt_disk.py image "$O/d" hd_short "$O/r_f$n/hd.out" 2>/dev/null &&
			python3 -I tb/de25/pcxt_disk.py image "$O/d" fd_short "$O/r_f$n/fd.out" 2>/dev/null; then echo "FAIL fault not caught: ${x#* }"; f=1
		else echo "ok   fault caught: ${x#* }: $(grep -m1 '^FAIL' "$O/r_f$n/log" || echo "the image is wrong")"; fi; done
	grep -q 'the session ends' "$O/r_f11/log" || { echo "FAIL f11: no restart"; f=1; }
	for x in "10 no refresh while operation 3 runs" "11 the same after the restart, where the chip's start is checked anew"; do n=${x%% *}
		if grep -q 'SDRAM ERROR: \(no AUTO REFRESH for\|refresh interval\)' "$O/r_f$n/log" && grep -q '^FAIL the memory chip' "$O/r_f$n/log"; then echo "ok   fault caught: ${x#* }: $(grep -m1 '^FAIL the memory chip' "$O/r_f$n/log")"
		else echo "FAIL fault not caught: ${x#* }"; f=1; fi; done
	for x in "9 four" "1 three"; do good "f${x% *}" _short && same "f${x% *}" linkc && echo "ok   margin: all right with strobes ${x#* } clocks apart, not six:$(sed -n 's/.*;\( longest[^;]*\);.*/\1/p' "$O/r_f${x% *}/log")"; done
fi
if has stack; then
	V="16_477:m16:+MENU=80 16_fast:m16:+OCLAT=4 16_ram:m16:+OCLAT=60 1_477:m1:+MENU=80 1_fast:m1:+OCLAT=4"
	for v in $V; do n=${v%%:*} q=${v#*:}; bg sl_$n ok ${q%%:*} +MODE=link ${q#*:}; for x in 1 2; do bg st${x}_$n ok ${q%%:*} +MODE=lane +STACK=$x ${q#*:}; done; done
	bg st_full ok d +MODE=lane +STACK=2 +MENU=80; bg sl_full ok d +MODE=link +MENU=80; bg st_srst ok s +MODE=lane +STACK=2; bg st_srst477 ok s16 +MODE=lane +STACK=2 +MENU=80 +OCLAT=60
	for x in F0FF.4.100 F0FF.9.200 F000.8.5; do bg st_rst_$x ok m16 +MODE=lane +STACK=2 +RST=$x; done
	for x in 1 2 3; do bg st_in$x ok m16 +MODE=lane +STACK=2 +MENU=80 +INWORD=$x +MS=700; done
	# the order Main has chosen: four data records at most, the ring drained for a link message, then the task file
	D="+MODE=lane +STACK=2 +DEEP=4"; bg main4_477 ok m16 $D +MENU=80 +INWORD=1; bg main4_fast ok m16 $D +OCLAT=4 +INWORD=1; bg main4_srst ok s16 $D +MENU=80; bg main4_srst_fast ok s16 $D +OCLAT=60
	for x in F0FF.4.100 F0FF.5.5 F0FF.19.30; do bg main4_rst_$x ok m16 $D +MENU=80 +INWORD=1 +RST=$x; done
	bg st_f23_1 ok d +MODE=lane +STACK=2 +FLT=23 +MS=300; bg st_f24 ok m16 +MODE=lane +STACK=2 +FLT=24 +MS=300; wait
	for v in $V; do n=${v%%:*}; good sl_$n _many; for x in 1 2; do good st${x}_$n _many && same st${x}_$n sl_$n && echo "ok   st${x}_$n: as the link" && say st${x}_$n; done; done
	good sl_full; good st_full && same st_full sl_full && echo "ok   st_full: as the link" && say st_full
	for x in st_srst st_srst477; do good $x _srst && echo "ok   $x: $(grep '^R' "$O/r_$x/log")"; done
	for x in F0FF.4.100 F0FF.9.200 F000.8.5; do good st_rst_$x _many && grep -q 'reset at' "$O/r_st_rst_$x/log" && echo "ok   st_rst_$x: the machine's reset, then all right" || { echo "FAIL st_rst_$x"; f=1; }; done
	good main4_477 _many && same main4_477 sl_16_477 && good main4_fast _many && same main4_fast sl_16_fast && echo "ok   main4: as the link, $(grep '^I' "$O/r_main4_477/log")" && say main4_477
	for x in main4_srst main4_srst_fast; do good $x _srst && echo "ok   $x: $(grep '^R' "$O/r_$x/log")"; done
	for x in F0FF.4.100 F0FF.5.5 F0FF.19.30; do good main4_rst_$x _many && echo "ok   main4_rst_$x:$(sed -n 's/^  \(reset at\)/ \1/p' "$O/r_main4_rst_$x/log"), then all right"; done
	good st_in1 _many && same st_in1 sl_16_477 && echo "ok   st_in1: $(grep '^I' "$O/r_st_in1/log")"
	# not drained: the word goes ahead of records the host sent before it, which the bench must see; the guest's data are right all the same
	grep -q '^FAIL select 0: word 0004' "$O/r_st_in2/log" && same st_in2 sl_16_477 && echo "ok   st_in2: the word overtakes, the guest's view is the link's" || { echo "FAIL st_in2"; f=1; }
	for x in "in3 a read of F000 between two sectors" "f23_1 the next block without the guest's request" "f24 a floppy sector nobody asked for"; do n=${x%% *}; if ! grep -qx OK "$O/r_st_$n/log"; then echo "ok   caught: ${x#* }: $(grep -m1 '^FAIL' "$O/r_st_$n/log")"
		else grep '^L ' "$O/r_st_$n/log" > "$O/r_st_$n/L"; if cmp -s "$O/r_st_$n/L" "$O/r_sl_16_477/L"; then echo "FAIL not caught: $x"; f=1; else echo "ok   caught: ${x#* }: other requests than on the link"; fi; fi; done
fi
if has race; then
	R="6 7 8 9"; T="+STACK=2 +DEEP=4 +TRACE +MS=300"
	for m in link lane; do for r in $R; do for x in 2 4; do bg r${r}_$x$m flt race$r +MODE=$m +RACE=$x $T; done; done; bg r10_5$m flt race10 +MODE=$m +RACE=5 $T; done
	bg fresh flt c +MODE=lane +RACE=6 +TRACE
	for m in link lane; do bg r9_7$m flt race9 +MODE=$m +RACE=7 $T; done; bg r9_7no flt race9 +MODE=lane +RACE=7 +FLT=33 $T; bg r9_7nolink flt race9 +MODE=link +RACE=7 +FLT=33 $T   # before the poll
	for r in $R; do bg r${r}_no flt race$r +MODE=lane +RACE=2 +FLT=31 $T; done; bg r10_no flt race10 +MODE=lane +RACE=5 +FLT=31 $T
	for r in 6 9; do bg r${r}_nocopy flt race$r +MODE=lane +RACE=4 +FLT=32 $T; done; wait
	for m in link lane; do for v in $R; do for w in 2 4; do good r${v}_$w$m _race$v && echo "ok   r${v}_$w$m"; done; done; good r10_5$m _race10 && echo "ok   r10_5$m"; good r9_7$m _race9 && echo "ok   r9_7$m: the command came before the poll of the written sector"; done
	good fresh _short && grep -q 'starts afresh' "$O/r_fresh/log" && echo "ok   fresh: the host starts afresh with a command taken and not answered"
	for x in 6_no 7_no 8_no 9_no 10_no 6_nocopy 9_nocopy; do if grep -qx OK "$O/r_r$x/log"; then echo "FAIL not caught: race $x"; f=1; else echo "ok   caught: race $x: $(grep -m1 '^FAIL' "$O/r_r$x/log")"; fi; done
	for x in 9_7no 9_7nolink; do if (good r$x _race9) > "$O/w"; then echo "FAIL not caught: race $x"; f=1; else echo "ok   caught: the written sector lost: $(cut -c1-160 "$O/w")"; fi; done
fi
if has gap; then       # the old answer between the registers of a second command and the command, which comes a wait later
	T="+STACK=2 +DEEP=4 +TRACE +MS=300 +RACE=8"
	for v in 11 12; do for m in link lane; do for a in 3 5; do bg g${v}_$a$m flt race$v +MODE=$m +AT=$a $T; done; done; bg g${v}_no flt race$v +MODE=link +FLT=34 $T; done; wait
	for v in 11 12; do for m in link lane; do for a in 3 5; do good g${v}_$a$m _race$v && echo "ok   g${v}_$a$m: the answer came behind register $a, the command later"; done; done
		if (good g${v}_no _race$v) > "$O/w"; then echo "FAIL not caught: gap $v"; f=1; else echo "ok   caught: gap $v: $(cut -c1-160 "$O/w")"; fi; done
fi
if has guard; then
	M="+define+MISTER_LW +define+MISTER_OCRAM +define+MISTER_OCRAM_FIO"
	g() { # expected missing module or -, defines
		w=$1; shift
		# shellcheck disable=SC2086
		verilator --lint-only -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Isys -I. '-GCONF_STR="A;;"' $M "$@" --top-module hps_io sys/hps_io.sv > "$O/g.log" 2>&1 || :
		if [ "$w" = - ]; then ! grep -q %Error "$O/g.log"; else grep -q "$w" "$O/g.log"; fi && echo "ok   guard: $w" || { echo "FAIL guard: $w"; f=1; }
	}
	g - +define+MISTER_DE25 +define+MISTER_OCRAM_IDE +define+MISTER_OCRAM_UIO +define+MISTER_OCRAM_FIO_SELS=13
	g ocram_ide_needs_MISTER_DE25 +define+MISTER_OCRAM_IDE +define+MISTER_OCRAM_UIO +define+MISTER_OCRAM_FIO_SELS=13
	g ocram_ide_needs_MISTER_OCRAM_UIO +define+MISTER_DE25 +define+MISTER_OCRAM_IDE
	g ocram_ide_needs_MISTER_OCRAM_FIO_SELS +define+MISTER_DE25 +define+MISTER_OCRAM_IDE +define+MISTER_OCRAM_UIO
	g ocram_ide_needs_selects_0_and_3 +define+MISTER_DE25 +define+MISTER_OCRAM_IDE +define+MISTER_OCRAM_UIO +define+MISTER_OCRAM_FIO_SELS=5
fi
[ $f = 0 ] && echo "PASSED: pcxt_disk ($ARMS)" || { echo "FAILED: pcxt_disk"; exit 1; }
