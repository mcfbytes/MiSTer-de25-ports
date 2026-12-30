#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (docastle_emu_tb.sv, docastle_prog.py's made-up ROMs): the DE25 build's text with its macros
# beside the DE10 text with upstream's own video files from git, in the three memory maps. The three CPUs, inputs, the sprite engine,
# picture up to the scaler's input and sound must be the same on every clock (the board's own RGB: at each dot), the turned picture's
# DDR words the same in the same order. The DE25 text also runs with X as 1. The Z80 is a GHDL netlist of the VHDL on both sides.
# The DE10 side has one edit: its HPS_BUS is as wide as the framework's hps_io has it in this bench.
# usage: tb/de25/docastle_emu.sh [faults|crt]   (Verilator 5, GHDL, git)   env: DE25_TB_OUT, BASE (default master)
#   faults: planted faults that must be seen.   crt: on the DE10 text, the CRT offsets leave the scaler's dots as they are, but for H with CRT scale on
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/docastle_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' DoCastle_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' DoCastle_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | grep -v '/pll.sv$')
V=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
UP="$(ls rtl/jt89/*.v rtl/jt5205/*.v rtl/jtframe/*.v rtl/jtframe_osd/*.v) $(sed -n 's/.*VERILOG_FILE \([^ ]*\)$/\1/p' files.qip | tr -d '\r')"
for f in arcade_video.v video_mixer.sv video_freak.sv scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv math.sv; do git show "${BASE:-master}:sys/$f" > "$O/up/$f"; done
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
sed 's/inout  \[45:0\] HPS_BUS/inout [383:0] HPS_BUS/' Universal_DoCastle.sv > "$O/up/top.sv"
# the DE10 text of video_mixer.sv declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and
# shows black. The DE10 side's copy has the three nets declared outside.
sed -i -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL docastle_emu: video_mixer.sv's nets were not found"; exit 1; }
mkdir -p "$O/w08"
# shellcheck disable=SC2086
ghdl -a -C -fsynopsys -fexplicit -Wno-hide --std=93 --workdir="$O" $V && ghdl -a -C -fsynopsys -fexplicit -Wno-hide --std=08 -frelaxed --workdir="$O/w08" $V &&
	ghdl --synth -fsynopsys -fexplicit --std=08 -frelaxed --workdir="$O/w08" --out=verilog -gMode=0 -gT2Write=1 -gIOWait=1 T80se > "$O/T80se.v" 2> "$O/synth.log" ||
	{ echo "FAIL docastle_emu: the Z80"; exit 1; }
sed -i -E 's/^module (T80se|t80se)$/module T80se #(parameter Mode = 0, T2Write = 0, IOWait = 1)/' "$O/T80se.v"
build() {   # NAME X MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign "$2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module docastle_emu_tb -I"$O" -I. -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $3 $4 "$O/T80se.v" $LINK tb/de25/docastle_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL docastle_emu: $1 does not build"; exit 1; }
}
SYNC="sys/de25/sync_fix.sv sys/math.sv"
for p in castle runrun soccer; do python3 -I tb/de25/docastle_prog.py "$O/$p.bin" $p 1; done
build de10 0 "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 -DJTFRAME_WIDTH=240" "$UP $(ls "$O"/up/*)"
run() { "$O/$1/sim" $3 > "$O/$2.log" 2>&1 < /dev/null || true; }
fail=0
# LABEL ARGS DE10BUILD BUILD: the two builds beside each other
pair() {
	run "$3" "$3_$1" "$2"; run "$4" "$4_$1" "$2"
	for b in "$3" "$4"; do
		grep '^FAIL\|^PASS' "$O/${b}_$1.log" | sed "s/^/$1, $b: /"; grep -q '^PASS' "$O/${b}_$1.log" || { fail=1; grep -v "^SIG\|^DDR\|^DOT\|^- " "$O/${b}_$1.log" | tail -30; }
		grep '^SIG' "$O/${b}_$1.log" > "$O/$b.sig" || true; grep '^DDR' "$O/${b}_$1.log" > "$O/$b.ddr" || true
	done
	if [ "$(grep -c . "$O/$3.sig")" -gt 20 ] && cmp -s "$O/$3.sig" "$O/$4.sig"; then
		echo "ok   $1: alike at all $(grep -c . "$O/$3.sig") signatures, the last at clock $(tail -1 "$O/$3.sig" | cut -d' ' -f2)"
	else echo "FAIL $1: the texts differ from: $(diff "$O/$3.sig" "$O/$4.sig" | sed -n 2p)"; fail=1; fi
	if cmp -s "$O/$3.ddr" "$O/$4.ddr"; then echo "ok   $1: the DDR words alike, $(grep -c . "$O/$3.ddr") signatures of 20000"
	else echo "FAIL $1: the DDR words differ: $(diff "$O/$3.ddr" "$O/$4.ddr" | sed -n 2p)"; fail=1; fi
}
if [ "${1:-}" = faults ]; then
	n=0; run de10 de10_f "+rom=$O/castle.bin +frames=6"
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault 0 "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|") $SYNC"
		run fault fault "+rom=$O/castle.bin +frames=6"
		grep '^SIG\|^DDR' "$O/fault.log" > "$O/a" || true; grep '^SIG\|^DDR' "$O/de10_f.log" > "$O/b"
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-40)"; fi
	done <<'EOF2'
main_rom~de25/../rtl/docastle_rom.sv~s/ioctl_addr < 25'h10000)/ioctl_addr < 25'h07000)/
char_rom~de25/../rtl/docastle_rom.sv~s/.wa(char_wr_off\[13:0\])/.wa(ioctl_addr[13:0])/
prom~de25/../rtl/docastle_rom.sv~s/ioctl_addr < 25'h48400),/ioctl_addr < 25'h48280),/
work_ram~de25/../rtl/docastle_main.sv~s/.wa(ram_addr)/.wa({1'b0,ram_addr[11:0]})/
staging~de25/../rtl/docastle_spritecpu.sv~s/.we(main_we)/.we(main_we \&\& !main_addr[8])/
occupied~de25/../rtl/docastle_video.sv~s/ \&\& !line0_even_q\[9\]//
order~de25/../rtl/docastle_video.sv~s/scan_next = 7'd127;/scan_next = 7'd126;/
EOF2
	[ $fail = 0 ] && echo "PASSED: docastle_emu faults, $n seen" || { echo "FAILED: docastle_emu faults"; exit 1; }
	exit 0
fi
if [ "${1:-}" = crt ]; then      # CRT H offset +7, -8, V offset +7, -8, both, against none; the CRT scale is off
	n=0
	for fx in 0 8; do fr=$((3 - fx / 4))      # and with HQ2x
		run de10 crt_off "+rom=$O/castle.bin +frames=$fr +st=${fx}0000000000000004"; grep '^DOT' "$O/crt_off.log" > "$O/a"
		for v in 01C0000000000004 0200000000000004 1C00000000000004 2000000000000004 21C0000000000004; do
			n=$((n + 1)); run de10 crt_on "+rom=$O/castle.bin +frames=$fr +st=$fx$v"; grep '^DOT' "$O/crt_on.log" > "$O/b" || true
			if [ "$(grep -c . "$O/b")" -gt 4 ] && cmp -s "$O/a" "$O/b"; then echo "ok   crt $fx$v: the same dots, $(grep -c . "$O/b") signatures"
			else echo "FAIL crt $fx$v: $(diff "$O/a" "$O/b" | sed -n 2p)"; fail=1; fi
		done
	done
	# with CRT scale +3 the V offset still does nothing, but the H offset moves the scaler's picture: so H stays in this board's menu
	for v in 1C000000000000004 1DC00000000000004 1C1C0000000000004; do run de10 "crt_$v" "+rom=$O/castle.bin +frames=3 +dots=0 +st=$v"; grep '^DOT' "$O/crt_$v.log" > "$O/$v" || true; done
	if [ "$(grep -c . "$O/1C000000000000004")" -gt 4 ] && cmp -s "$O/1C000000000000004" "$O/1DC00000000000004"; then echo "ok   crt scale and V: the same dots"; else echo "FAIL crt scale and V"; fail=1; fi
	if cmp -s "$O/1C000000000000004" "$O/1C1C0000000000004"; then echo "FAIL crt scale and H: the same dots"; fail=1; else echo "ok   crt scale and H: other dots"; fi
	[ $fail = 0 ] && echo "PASSED: docastle_emu crt, $n settings" || { echo "FAILED: docastle_emu crt"; exit 1; }
	exit 0
fi
build de25 0 "$D" "$A5 $SYNC"
build de25x 1 "$D" "$A5 $SYNC"
pair castle "+rom=$O/castle.bin" de10 de25
pair castle_x "+rom=$O/castle.bin" de10 de25x
pair runrun_hq2x "+rom=$O/runrun.bin +game=2 +frames=6 +st=80000000000000002" de10 de25      # HQ2x, turned clockwise
pair soccer_crt "+rom=$O/soccer.bin +game=7 +st=500000000000000004" de10 de25                # CRT 25 %, not turned, V-Integer
pair soccer_scale "+rom=$O/soccer.bin +game=8 +dots=0 +st=1C1C0000000000004" de10 de25         # CRT scale +3 with H offset +7, not turned
# the controls
run de25 c1 "+rom=$O/castle.bin +frames=1 +nopad"; grep -q '^FAIL each pad' "$O/c1.log" && echo "ok   control: no pad sent is seen" || { echo "FAIL control: pads"; fail=1; }
run de25 c2 "+rom=$O/castle.bin +frames=6 +st=80000000000000000 +tw=72"; grep -q '^FAIL no dot of the turned' "$O/c2.log" && echo "ok   control: the plain DDR port (72 ns) loses dots with HQ2x" || { echo "FAIL control: the plain port"; fail=1; }
[ $fail = 0 ] && echo "PASSED: docastle_emu" || { echo "FAILED: docastle_emu"; exit 1; }
