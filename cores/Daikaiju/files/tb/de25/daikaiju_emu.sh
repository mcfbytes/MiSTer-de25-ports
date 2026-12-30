#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (daikaiju_emu_tb.sv, daikaiju_prog.py's made-up ROMs): the DE25 build's text with its macros beside
# the DE10 text with upstream's own video files from git. The three CPUs, the scores, the picture up to the scaler's input, the
# framebuffer's settings and the sound must be the same on every clock, and the DDR writes the same in the same order.
# usage: tb/de25/daikaiju_emu.sh [1 | 2 | faults]   (Verilator 5, git; default both halves)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
W=${1:-12}
O=${DE25_TB_OUT:-tb/out/de25}/daikaiju_emu_$W; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Daikaiju_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Daikaiju_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | grep -v 'rtl/pll\.sv\|jt12\.vhd')
UP="$(sed -n 's/.*VERILOG_FILE \([^ ]*\)$/\1/p' files.qip | tr -d '\r') $(sed -n 's/.*VERILOG_FILE.*qip_path) \(.*\)\].*/rtl\/sound_vendor\/\1/p' rtl/sound_vendor/daikaiju_sound.qip | tr -d '\r')"
for f in scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv; do git show "${BASE:-master}:sys/$f" | tr -d '\r' > "$O/up/$f"; done
# upstream takes sync_fix from its sys/arcade_video.v or sys_top.v
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/de25/sync_fix.sv"
build() {   # NAME X MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign "$2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module daikaiju_emu_tb -I"$O" -I. -Isys -Isys/de25 -Irtl/mcu_vendor --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $3 $4 $LINK tb/de25/daikaiju_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL daikaiju_emu: $1 does not build"; exit 1; }
}
for s in 1 2; do mkdir -p "$O/seed$s"; python3 -I tb/de25/daikaiju_prog.py "$O/seed$s" $s; done
DE10() { build "$1" "$2" "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1" "$UP $(ls "$O"/up/*)"; }
DE10 de10 0
run() { "$O/$1/sim" $3 > "$O/$2.log" 2>&1 < /dev/null || true; }
fail=0
# LABEL SET ARGS DE10BUILD BUILD: the two builds beside each other
pair() {
	run "$4" "$4_$1" "+roms=$O/$2 $3" & q=$!; run "$5" "$5_$1" "+roms=$O/$2 $3"; wait $q
	for b in "$4" "$5"; do
		grep '^FAIL\|^PASS' "$O/${b}_$1.log" | sed "s/^/$1, $b: /"; grep -q '^PASS' "$O/${b}_$1.log" || { fail=1; grep -v "^SIG\|^- " "$O/${b}_$1.log" | tail -34; }
		grep '^SIG' "$O/${b}_$1.log" > "$O/$b.sig" || true
	done
	if [ "$(grep -c . "$O/$4.sig")" -gt 100 ] && cmp -s "$O/$4.sig" "$O/$5.sig"; then
		echo "ok   $1: alike at all $(grep -c . "$O/$4.sig") signatures, the last at clock $(grep '^SIG [0-9]' "$O/$4.sig" | tail -1 | cut -d' ' -f2)$(grep -o ', at most .* waiting' "$O/$5_$1.log")"
	else echo "FAIL $1: the texts differ from: $(diff "$O/$4.sig" "$O/$5.sig" | sed -n 2p)"; fail=1; fi
}
if [ "$W" = faults ]; then
	run de10 de10_f "+roms=$O/seed1 +frames=5"; grep -q "^PASS" "$O/de10_f.log" || { echo "FAIL faults: the DE10 text itself fails"; exit 1; }
	grep '^SIG' "$O/de10_f.log" > "$O/b"; n=0
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault 0 "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|")"
		run fault fault "+roms=$O/seed1 +frames=5"; grep '^SIG' "$O/fault.log" > "$O/a" || true
		if cmp -s "$O/a" "$O/b"; then     # alike: a failed check of the bench itself still sees it
			if grep -q '^FAIL [^d]' "$O/fault.log"; then echo "ok   fault $name: seen, $(grep -m1 '^FAIL' "$O/fault.log")"; else echo "FAIL fault $name: not seen"; fail=1; fi else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-40)"; fi
	done <<'EOF2'
tiles~de25/../rtl/video_renderer.sv~s/\.we(reset_n \&\& scan_valid_d \&\& scan_address_d<14'h2000 \&\& scan_address_d\[0\])/.we(reset_n \&\& scan_valid_d \&\& scan_address_d<14'h1000 \&\& scan_address_d[0])/
graphics~de25/../rtl/video_renderer.sv~s/gfx1_lo_q <= gfx1_lo\[char_rom_address\]/gfx1_lo_q <= gfx1_lo[char_rom_address ^ 15'h4000]/
score_ram~de25/../rtl/video_memory.sv~s/hiscore_read_data <= hiscore_ram\[hiscore_address\]/hiscore_read_data <= hiscore_ram[hiscore_address ^ 14'd1]/
sound_ram~de25/../rtl/sound_board.sv~s/\.ra(cpu_addr\[10:0\])/.ra({1'b0, cpu_addr[9:0]})/
work_ram~de25/rtl/jtframe_dual_ram_a5.sv~s/\.wren_b(we1)/.wren_b(1'b0)/
queue~de25/../rtl/ddram_write_fifo.sv~s/head_from_ram <= !((count == 1)/head_from_ram <= !((count == 2)/
EOF2
	[ $fail = 0 ] && echo "PASSED: daikaiju_emu faults, $n seen" || { echo "FAILED: daikaiju_emu faults"; exit 1; }
	exit 0
fi
build de25 0 "$D" "$A5"
case $W in *1*)
	pair turned seed1 "+frames=5" de10 de25
	pair original_speed seed2 "+frames=3 +speed=1 +ori=1 +fx=2" de10 de25
	run de25 c1 "+roms=$O/seed1 +frames=1 +nopad"; grep -q '^FAIL each pad' "$O/c1.log" && echo "ok   control: no pad sent is seen" || { echo "FAIL control: pads"; fail=1; };;
esac
case $W in *2*)
	DE10 de10x 1
	build de25x 1 "$D" "$A5"
	pair x_as_1 seed2 "+frames=5 +speed=2 +ori=1" de10x de25x
	pair upside_down_crt seed1 "+frames=2 +ori=3 +crt=2 +fx=1" de10x de25x
	run de25 c2 "+roms=$O/seed1 +frames=1 +fx=1 +tw=400"; grep -q '^FAIL .* DDR writes' "$O/c2.log" && echo "ok   control: a port that takes 400 ns loses dots" || { echo "FAIL control: the slow port"; fail=1; };;
esac
[ $fail = 0 ] && echo "PASSED: daikaiju_emu $W" || { echo "FAILED: daikaiju_emu $W"; exit 1; }
