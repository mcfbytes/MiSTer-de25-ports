#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (pacman_emu_tb.sv, pacman_prog.py's made-up ROMs): the DE25 build's text with its macros beside
# the DE10 text with upstream's own video files from git. The CPU, the score system, sound, the picture up to the scaler's
# input and the turned picture's DDR words must be the same on every clock. The VHDL is a GHDL netlist on both sides.
# Five game numbers, in two parts (a slot ends after 20 minutes): Pac-Man, Van-Van Car, Dream Shopper, Ali Baba, Jr. Pac-Man (the memory maps, the three sound parts).
# The DE10 side has two edits: HPS_BUS as wide as the framework's hps_io has it, and tb/de25/pacman_net.sh's.
# usage: tb/de25/pacman_emu.sh [maps|faults]   no argument: three runs and the controls; maps: the other three   (Verilator 5, GHDL, git)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pacman_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Pacman_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' Pacman_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | grep -v '/pll.sv$')
for f in arcade_video.v video_mixer.sv video_freak.sv scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv math.sv; do git show "${BASE:-master}:sys/$f" > "$O/up/$f"; done
for f in rtl/hiscore.v rtl/pause.v rtl/ym2149.sv; do git show "${BASE:-master}:$f" > "$O/up/$(basename $f)"; done
git show "${BASE:-master}:Arcade-Pacman.sv" | sed 's/inout  \[48:0\] HPS_BUS/inout [383:0] HPS_BUS/' > "$O/up/top.sv"
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
# the DE10 text of video_mixer.sv declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and
# shows black. The DE10 side's copy has the three nets declared outside.
sed -i -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL pacman_emu: video_mixer.sv's nets were not found"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
sh tb/de25/pacman_net.sh de25 "$O"; sh tb/de25/pacman_net.sh de10 "$O"
build() {   # NAME MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O1" --timescale 1ns/1ps --top-module pacman_emu_tb -I"$O" -I. -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $2 $3 tb/de25/pacman_models.sv $LINK tb/de25/pacman_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL pacman_emu: $1 does not build"; exit 1; }
}
SYNC="sys/de25/sync_fix.sv sys/math.sv"
python3 -I tb/de25/pacman_prog.py "$O"
build de10 "-DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1" "$(ls "$O"/up/*) $O/pacman_de10.v"
run() { "$O/$1/sim" "+dir=$O" $3 > "$O/$2.log" 2>&1 < /dev/null || true; }
sigs() { grep '^SIG\|^DDR\|^UP\|^PIC' "$O/$1.log" > "$O/$2" || true; }
fail=0
# LABEL ARGS: the two builds beside each other
pair() {
	run de10 "de10_$1" "$2"; run de25 "de25_$1" "$2"
	for b in de10 de25; do
		grep '^FAIL\|^PASS' "$O/${b}_$1.log" | sed "s/^/$1, $b: /"; grep -q '^PASS' "$O/${b}_$1.log" || { fail=1; grep -v "^SIG\|^DDR\|^- " "$O/${b}_$1.log" | tail -30; }
		sigs "${b}_$1" "$b.sig"
	done
	if [ "$(grep -c '^SIG' "$O/de10.sig")" -gt 20 ] && cmp -s "$O/de10.sig" "$O/de25.sig"; then
		echo "ok   $1: alike, $(grep -c '^SIG' "$O/de10.sig") machine and picture signatures, $(grep -c '^DDR' "$O/de10.sig") of the DDR words"
	else echo "FAIL $1: the texts differ from: $(diff "$O/de10.sig" "$O/de25.sig" | sed -n 2p)"; fail=1; fi
}
if [ "${1:-}" = faults ]; then
	n=0; run de10 de10_f "+frames=2"; sigs de10_f b
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|") $SYNC $O/pacman_de25.v"
		run fault fault "+frames=2"; sigs fault a
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-60)"; fi
	done <<'EOF2'
no_hold_b~de25/rtl/pacman_ram_a5.sv~s/assign q_b = took ? qb : held;/assign q_b = 8'h00;/
read_enable~de25/rtl/pacman_ram_a5.sv~s/if (re) q <= mem\[ra\];/q <= mem[ra];/
pause_line~de25/../Arcade-Pacman.sv~s/\.pause(pause_cpu),/.pause(1'b0),/
EOF2
	[ $fail = 0 ] && echo "PASSED: pacman_emu faults, $n seen" || { echo "FAILED: pacman_emu faults"; exit 1; }
	exit 0
fi
build de25 "$D" "$A5 $SYNC $O/pacman_de25.v"
if [ "${1:-}" != maps ]; then
pair pacman ""
pair pacman_hq2x_flip "+st=88"                                   # HQ2x, Flip Screen
pair vanvan "+game=12 +st=10 +dots=0 +score=0"                   # CRT 25 %, turned counterclockwise, two SN76489
else
pair dshop "+game=14 +dots=0 +score=0"                           # counterclockwise, YM2149
pair alibaba "+game=10 +st=1004 +score=0"                        # not turned, autosave on, the second RAM
pair jr "+game=18 +rom=jr.bin +dots=0 +score=0"                  # the 64K program ROM and its download decryption
fi
if [ "${1:-}" != maps ]; then
run de25 c1 "+frames=1 +nopad"; sigs c1 a; run de25 c0 "+frames=1"; sigs c0 b
if cmp -s "$O/a" "$O/b"; then echo "FAIL control: the pads change nothing"; fail=1; else echo "ok   control: no pad sent is seen"; fi
run de25 c2 "+frames=6 +st=8 +tw=72"; grep -q '^     DDR writes lost' "$O/c2.log" && echo "ok   control: the plain DDR port (72 ns) loses dots with HQ2x" || { echo "FAIL control: the plain port"; fail=1; }
fi
[ $fail = 0 ] && echo "PASSED: pacman_emu ${1:-}" || { echo "FAILED: pacman_emu"; exit 1; }
