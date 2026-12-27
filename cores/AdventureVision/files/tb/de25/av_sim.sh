#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs the whole of AdventureVision.sv (both CPUs, mirror, frame buffer, raster, mixer) from power-on with a small test
# cartridge (av_sim.cpp), its DE25 text and its DE10 text, on the netlists av_top.sh left. The two must give the same
# trace on every clock; the raster, the cartridge pages and the sound are checked too. --faults: planted faults must fail.
# usage: tb/de25/av_top.sh && tb/de25/av_sim.sh [--faults]
# env: AV_SIM_FRAMES (video frames, default 30, 60 are one second; 95 or more press every button of both pads), DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; N=$(cd "$O/av_top" && pwd) || { echo "FAIL av_sim: run av_top.sh first"; exit 1; }
O=$(cd "$O" && pwd)/av_sim; mkdir -p "$O"
F=${AV_SIM_FRAMES:-30}
build() {   # name, core file, machine netlist, macros and files
	n=$1 c=$2 k=$3; shift 3
	verilator --cc --exe --build -j 1 -O3 -CFLAGS -O2 --x-assign fast --x-initial unique -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
		-Wno-PROCASSWIRE -I"$N" -I. -Isys --top-module av_sim_tb --Mdir "$O/$n" "$@" tb/de25/av_sim_tb.sv "$c" sys/video_mixer.sv \
		sys/video_freak.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv "$k" \
		"$N/av_video.v" "$N/dpram.v" "$PWD/tb/de25/av_sim.cpp" > "$O/$n.build" 2>&1 ||
		{ echo "FAIL av_sim: $n does not build"; grep -A3 -E '%Error|error:' "$O/$n.build" | cut -c1-200 | head -20; exit 1; }
}
A5="-DMISTER_DE25 sys/de25/de25_rst_sync.sv"
fail=0
# shellcheck disable=SC2086
build de25 AdventureVision.sv "$N/av_machine_rom.v" $A5
run() { "$O/$1/Vav_sim_tb" +frames="$F" +pic "+verilator+rand+reset+${3:-0}" +verilator+seed+7 > "$O/$2.log" 2>&1 || true; }
if [ "${1:-}" != --faults ]; then
	# the DE10 text is read by giving its guards a name nobody sets. The framework's files keep the DE25 text: the DE10 arm of
	# sys/video_mixer.sv uses nets of an unnamed generate block, which only Quartus 17 finds outside it (black here)
	sed 's/MISTER_DE25/AV_NEVER_SET/' AdventureVision.sv > "$O/de10.sv"
	# shellcheck disable=SC2086
	build de10 "$O/de10.sv" "$N/av_machine_rom.v" $A5
	# the same with the COP411's RAM starting at zero, as upstream's simulation text has it (generic_ram_ena.vhd)
	sed '/^module generic_ram_ena_Brtl_5_4/,/^endmodule/s/^  reg \[3:0\] mem_q\[31:0\].*/&\n  integer av_i; initial for (av_i = 0; av_i < 32; av_i = av_i + 1) mem_q[av_i] = 0;/' "$N/av_machine_rom.v" > "$O/copram.v"
	[ "$(grep -c 'integer av_i' "$O/copram.v")" = 1 ] || { echo "FAIL av_sim: the COP411's RAM is not found"; exit 1; }
	# shellcheck disable=SC2086
	build copram AdventureVision.sv "$O/copram.v" $A5
	run de25 de25; run de10 de10; run de25 rand 2; run copram copram 2
	for r in de25 de10 rand copram; do grep -E '^(PASSED|FAIL)' "$O/$r.log" | sed "s/^/$r: /"; grep -q '^PASSED' "$O/$r.log" || fail=1; done
	cmp "$O/de25.log" "$O/de10.log" && echo "av_sim: the DE25 and the DE10 text agree on every clock of $F frames" || fail=1
	# Registers and RAMs without a start value begin at random: every frame of the reference but the first must appear in the same
	# order (less the last four: the random run counts some frames before the power-on reset ends). The sound chip's program uses
	# RAM it never wrote, so with that RAM random only the picture and the cartridge bus must be the same; with it at zero, the sound too
	seq() { grep '^frame' "$O/$1.log" | sed "s/^frame [0-9]* //; s/ $2.*//"; }
	same() { k=$(seq de25 "$2" | sed 1d | head -n -4); [ -n "$k" ] && seq "$1" "$2" | tr '\n' '~' | grep -qF "$(echo "$k" | tr '\n' '~')" &&
		echo "av_sim: random power-up, $3: the same $(echo "$k" | wc -l) frames" || { echo "FAIL av_sim: random power-up, $3: the frames differ"; fail=1; }; }
	same rand sound "picture and cartridge bus"
	same copram audio "sound too, with the COP411's RAM at zero"
else
	F=12; run de25 ref; grep -q '^PASSED' "$O/ref.log" || { echo "FAIL av_sim: no clean reference"; exit 1; }
	fault() {   # name, file (sv or net), sed text
		cp AdventureVision.sv "$O/$1.sv"; cp "$N/av_machine_rom.v" "$O/$1.v"
		if [ "$2" = sv ]; then f="$O/$1.sv"; else f="$O/$1.v"; fi
		b=$(cksum < "$f"); sed -i "$3" "$f"; [ "$b" != "$(cksum < "$f")" ] || { echo "FAIL av_sim: fault $1 is not planted"; fail=1; return; }
		# shellcheck disable=SC2086
		build "f_$1" "$O/$1.sv" "$O/$1.v" $A5; run "f_$1" "f_$1"
		grep -qE '^(PASSED|FAILED): av_sim run, 12 frames' "$O/f_$1.log" || { echo "FAIL av_sim: fault $1's run did not end"; fail=1; return; }
		if cmp -s "$O/ref.log" "$O/f_$1.log"; then echo "FAIL av_sim: fault $1 not seen"; fail=1; else echo "fault $1: seen, $(diff "$O/ref.log" "$O/f_$1.log" | grep -c '^> frame') of 12 frames differ"; fi
	}
	fault cart_addr sv 's/ioctl_addr\[11:0\]/ioctl_addr[12:1]/'
	fault exp_bus   sv 's/\.exp_d_i           (vdd8_s)/.exp_d_i           (8'"'"'hFE)/'
	fault exp_p1    sv 's/vdd8_s\[7:3\]/5'"'"'b01111/'
	fault exp_p2    sv 's/vdd8_s\[3:0\]/4'"'"'b0111/'
	fault exp_t0    sv 's/vdd8_s\[0\]/1'"'"'b0/'
	fault psw_por   net "/^module av_por_Bspartan_6315_19/,/^endmodule/s/19'b0000001100010101011/19'b0/"
fi
[ $fail = 0 ] && echo "av_sim: PASS" || { echo "av_sim: FAIL"; exit 1; }
