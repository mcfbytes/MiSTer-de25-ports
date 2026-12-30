#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (nintendo8080_emu_tb.sv, nintendo8080_prog.py's made-up ROMs): the DE25 build's text with its macros
# beside the DE10 text with upstream's own video files from git. CPU, inputs, picture up to the scaler's input, sound and scores must
# be the same on every clock, the turned picture's DDR words the same in the same order. The DE25 text also runs with X as 1.
# usage: tb/de25/nintendo8080_emu.sh [faults|crt]   (Verilator 5, git)   env: DE25_TB_OUT, BASE (default master)
#   faults: planted faults that must be seen.   crt: on the DE10 text, CRT Adjust leaves the scaler's dots as they are, but for a wide picture too far left: that is cropped
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/nintendo8080_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Nintendo8080_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Nintendo8080_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | grep -v '/pll.sv$')
UP=$(sed -n 's/.*VERILOG_FILE \([^ ]*\)$/\1/p' files.qip | tr -d '\r' | grep -v '^rtl/pll')
for f in arcade_video.v scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv math.sv; do git show "${BASE:-master}:sys/$f" > "$O/up/$f"; done
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
build() {   # NAME X MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign "$2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module nintendo8080_emu_tb -I"$O" -I. -Irtl -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $3 $4 $LINK tb/de25/nintendo8080_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL nintendo8080_emu: $1 does not build"; exit 1; }
}
SYNC="sys/de25/sync_fix.sv sys/math.sv"
python3 -I tb/de25/nintendo8080_prog.py "$O/a.bin" 1; python3 -I tb/de25/nintendo8080_prog.py "$O/b.bin" 77
build de10 0 "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1" "$UP $(ls "$O"/up/*)"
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
	n=0; run de10 de10_f "+rom=$O/a.bin +frames=1"
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault 0 "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|") $SYNC"
		run fault fault "+rom=$O/a.bin +frames=1"
		grep '^SIG\|^DDR' "$O/fault.log" > "$O/a" || true; grep '^SIG\|^DDR' "$O/de10_f.log" > "$O/b"
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-40)"; fi
	done <<'EOF2'
main_rom~de25/../rtl/n8080_board.sv~s/load_addr < 16'h4000),.wa/load_addr < 16'h2000),.wa/
prom~de25/../rtl/n8080_board.sv~s/load_addr >= 16'h4400 \&\& load_addr < 16'h4800),/load_addr >= 16'h4000 \&\& load_addr < 16'h4400),/
ram_copy~de25/../rtl/n8080_board.sv~s/ram_video (.clk(clk),.we(ram_we)/ram_video (.clk(clk),.we(cpu_ram_we \&\& h[0])/
borrow~de25/../rtl/n8080_board.sv~s/(!reset && pause && debug_req && debug_wr);/1'b0;/
sound_rom~de25/../rtl/n8080_mcs48.sv~s/rom (.clk(clk),.we(load_wr)/rom (.clk(clk),.we(load_wr \&\& load_addr != 16)/
sound_ram~de25/../rtl/n8080_mcs48.sv~s/.wa(ram_address\[5:0\])/.wa({1'b0,ram_address[4:0]})/
turn~de25/../rtl/n8080_rotation.sv~s/.rotate_ccw(rotate_ccw), .no_rotate/.rotate_ccw(!rotate_ccw), .no_rotate/
EOF2
	[ $fail = 0 ] && echo "PASSED: nintendo8080_emu faults, $n seen" || { echo "FAILED: nintendo8080_emu faults"; exit 1; }
	exit 0
fi
if [ "${1:-}" = crt ]; then      # H-Size +1, +2, -4, H-Position +16, -16, V-Position +4, -4, H-Size +4 with H-Position +16 against CRT Adjust off, no HQ2x, not turned
	run de10 crt_off "+rom=$O/a.bin +frames=1 +st=1000"; grep '^DOT' "$O/crt_off.log" > "$O/a"; n=0
	for st in 31000 51000 111000 811000 1011000 8011000 10011000 891000; do
		n=$((n + 1)); run de10 crt_on "+rom=$O/a.bin +frames=1 +st=$st"; grep '^DOT' "$O/crt_on.log" > "$O/b" || true
		if [ "$(grep -c . "$O/b")" -gt 10 ] && cmp -s "$O/a" "$O/b"; then echo "ok   crt $st: the same dots, $(grep -c . "$O/b") signatures"; else echo "FAIL crt $st: $(diff "$O/a" "$O/b" | sed -n 2p)"; fail=1; fi
	done
	# H-Size +3, +4, +1 with H-Position -12, +2 with -16: the end of each line is lost, so the DE10's whole frames have fewer than 57344 dots
	c=0
	while read -r st want; do
		c=$((c + 1)); run de10 crt_crop "+rom=$O/a.bin +frames=1 +st=$st"; got=$(sed -n 's/^PIC frame 4: \([0-9]*\) dots.*/\1/p' "$O/crt_crop.log")
		if [ "$got" = "$want" ]; then echo "ok   crt $st: cropped, $got dots a frame"; else echo "FAIL crt $st: '$got' dots a frame, not $want"; fail=1; fi
	done <<'EOF3'
71000 56000
91000 54432
e31000 56672
1051000 53984
EOF3
	[ $fail = 0 ] && echo "PASSED: nintendo8080_emu crt, $n settings alike, $c cropped" || { echo "FAILED: nintendo8080_emu crt"; exit 1; }
	exit 0
fi
build de25 0 "$D" "$A5 $SYNC"
build de25x 1 "$D" "$A5 $SYNC"
pair plain "+rom=$O/a.bin" de10 de25
pair plain_x "+rom=$O/a.bin" de10 de25x
pair hq2x_cw "+rom=$O/b.bin +frames=3 +st=80002400" de10 de25                  # HQ2x, clockwise, cocktail
pair crt_across "+rom=$O/b.bin +frames=1 +st=1500005000" de10 de25             # CRT 25 %, not turned, by 180 degrees, V-integer-, a DIP switch
# the controls
run de25 c1 "+rom=$O/a.bin +frames=1 +nopad"; grep -q '^FAIL each pad' "$O/c1.log" && echo "ok   control: no pad sent is seen" || { echo "FAIL control: pads"; fail=1; }
run de25 c2 "+rom=$O/a.bin +frames=3 +st=2000 +tw=72"; grep -q '^FAIL no dot of the turned' "$O/c2.log" && echo "ok   control: the plain DDR port (72 ns) loses dots with HQ2x" || { echo "FAIL control: the plain port"; fail=1; }
[ $fail = 0 ] && echo "PASSED: nintendo8080_emu" || { echo "FAILED: nintendo8080_emu"; exit 1; }
