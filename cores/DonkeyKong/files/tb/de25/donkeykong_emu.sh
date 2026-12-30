#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (donkeykong_emu_tb.sv, donkeykong_prog.py's made-up ROMs): the DE25 build's text with its
# macros beside the DE10 text with upstream's own files from git. The CPU, the sound board's addresses, the score system,
# sound, the picture up to the scaler's input and the turned picture's DDR words must be the same on every clock.
# The processors are one GHDL netlist on both sides. The RAMs: de25/rtl/dkong_ram_a5.sv beside a model of rtl/dpram.vhd.
# Six runs in three parts (a slot ends after 20 minutes): Donkey Kong, the same with HQ2x and Flip Screen; Donkey Kong
# Junior's memory map with the emulated effects, Radar Scope; Donkey Kong 3, Pest Place. The DE10 side's edits: HPS_BUS as wide as hps_io
# has it, two connections to ports that are not there taken out, one
# signed array declared unsigned, and the delays that stand for a made clock's lead (below).
# usage: tb/de25/donkeykong_emu.sh [maps|more|faults]   (Verilator 5, GHDL, git)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/donkeykong_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' DonkeyKong_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' DonkeyKong_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip | grep -v '/pll.sv$')
for f in arcade_video.v video_mixer.sv video_freak.sv scandoubler.v hq2x.sv gamma_corr.sv video_freezer.sv math.sv; do git show "${BASE:-master}:sys/$f" > "$O/up/$f"; done
CORE=$(sed -n 's/.*VERILOG_FILE.*qip_path) \.\.\/\(rtl\/[^ "]*\) .*/\1/p; s/.*VERILOG_FILE.*qip_path) "\?\.\.\/\(rtl\/[^ "]*\)"\? .*/\1/p' de25/files_de25.qip | sort -u)
for f in $CORE; do git show "${BASE:-master}:$f" > "$O/up/$(basename $f)"; done
# two connections to ports that are not there, which Quartus 17 drops and Verilator refuses
sed -i '/\.p2_low_imp_o(),/d' "$O/up/i8035ip.v"; sed -i '/\.I_DB(\/\*W_2N_DO\*\/),/d' "$O/up/dkong_top.v"
# and one array of signed elements on an unsigned port: the same bits
sed -i 's/wire signed\[15:0\] mixer_input\[1:0\];/wire [15:0] mixer_input[1:0];/' "$O/up/dk_walk.sv"
# upstream's made clocks see in a zero-delay simulator what was written on the same edge; in logic the data come after
# the clock. As in donkeykong_obj.sh: the RAM data (QD), W_HD and the fed-back W_5F2_Q[0] arrive late on the DE10 side.
sed -i -e 's/\r$//' -e 's/W_HD <= W_RAM_7M_DOBn\[8:1\];/W_HD <= #`QD W_RAM_7M_DOBn[8:1];/' \
	-e 's/W_FLIP_3 | W_5F2_Q\[0\];/W_FLIP_3 | W_5F2_Q0_LATE;\nwire #`QD W_5F2_Q0_LATE = W_5F2_Q[0];/' "$O/up/dkong_obj.v"
[ "$(grep -c '`QD' "$O/up/dkong_obj.v")" = 2 ] || { echo "FAIL donkeykong_emu: the delays did not apply"; exit 1; }
# upstream stops the sound clock with `clk & ~paused`: unpausing just after an edge makes one late pulse, which the device's
# gate does not. The DE10 side's copy gates whole pulses too, so that the rest can be compared clock for clock.
sed -i -e 's/\r$//' -e 's/\.W_CLK_24576M(W_CLK_24576M & ~paused),/.W_CLK_24576M(W_CLK_SND),/' \
	-e 's/^dkong_soundboard dkong_soundboard(/reg snd_en = 1'"'"'b0; always @(*) if (!W_CLK_24576M) snd_en = ~paused;\nwire W_CLK_SND = W_CLK_24576M \& snd_en;\n&/' "$O/up/dkong_top.v"
[ "$(grep -c W_CLK_SND "$O/up/dkong_top.v")" = 2 ] || { echo "FAIL donkeykong_emu: the sound clock's gate was not found"; exit 1; }
git show "${BASE:-master}:Arcade-DonkeyKong.sv" | sed 's/inout  \[48:0\] HPS_BUS/inout [383:0] HPS_BUS/' > "$O/up/top.sv"
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
# the DE10 text of video_mixer.sv declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and
# shows black. The DE10 side's copy has the three nets declared outside.
sed -i -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL donkeykong_emu: video_mixer.sv's nets were not found"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
sh tb/de25/donkeykong_net.sh "$O"
build() {   # NAME MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O1" --timescale 1ns/1ps --top-module donkeykong_emu_tb -I"$O" -I. -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $2 $3 "$O/cpus.v" $LINK tb/de25/donkeykong_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL donkeykong_emu: $1 does not build"; exit 1; }
}
SYNC="sys/de25/sync_fix.sv sys/math.sv"
python3 -I tb/de25/donkeykong_prog.py "$O"
build de10 "-DQD=3 -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1" "$(ls "$O"/up/*) tb/de25/donkeykong_dpram_model.sv"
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
		build fault "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|") $SYNC tb/de25/donkeykong_models.sv"
		run fault fault "+frames=2"; sigs fault a
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-60)"; fi
	done <<'EOF2'
no_hold~de25/rtl/dkong_ram_a5.sv~s/assign q_a = took_a ? ra : held_a;/assign q_a = ra;/
rows_tap~de25/../rtl/dkong_obj.v~s/!W_5F2_Q\[0\] \&\& W_5F2_QB\[0\]) W_8H_Q/!W_5F2_Q[1] \&\& W_5F2_QB[1]) W_8H_Q/
pause_gate~de25/../rtl/dkong_top.v~s/\.ena(~paused)/.ena(1'b1)/
EOF2
	[ $fail = 0 ] && echo "PASSED: donkeykong_emu faults, $n seen" || { echo "FAILED: donkeykong_emu faults"; exit 1; }
	exit 0
fi
build de25 "$D" "$A5 $SYNC tb/de25/donkeykong_models.sv"
if [ "${1:-}" = more ]; then
pair dk3 "+game=2 +score=0"                                      # the memory maps of Donkey Kong 3 and Pest Place
pair pestplace "+game=4 +score=0"
elif [ "${1:-}" != maps ]; then
pair donkeykong ""
pair hq2x_flip "+st=88"                                          # HQ2x, Flip Screen
else
pair junior "+game=1 +st=50 +score=0"                            # Donkey Kong Junior's map, CRT 25 %, emulated effects
pair radarscope "+game=3 +st=4 +score=0"                         # the stars, not turned
fi
if [ -z "${1:-}" ]; then
run de25 c1 "+frames=1 +nopad"; sigs c1 a; run de25 c0 "+frames=1"; sigs c0 b
if cmp -s "$O/a" "$O/b"; then echo "FAIL control: the pads change nothing"; fail=1; else echo "ok   control: no pad sent is seen"; fi
run de25 c2 "+frames=6 +st=8 +tw=72"; grep -q '^     DDR writes lost' "$O/c2.log" && echo "ok   control: the plain DDR port (72 ns) loses dots with HQ2x" || { echo "FAIL control: the plain port"; fail=1; }
fi
[ $fail = 0 ] && echo "PASSED: donkeykong_emu ${1:-}" || { echo "FAILED: donkeykong_emu"; exit 1; }
