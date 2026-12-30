#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (airbustr_emu_tb.sv, airbustr_prog.py's made-up image): AirBuster.sv and everything under it, with the DE25
# build's macros and files and as the DE10 project's text; the machine must run the same on every clock, as it is, with HQ2x and a CRT effect, turned and at 180 degrees.
# Then one wrong ROM word must show. The comparison loads the first 0x60000 bytes (the size in a copy of the loader: the
# three programs) and finds the graphics in the SDRAM. With --full the DE25 build alone loads a whole image, the modules as they are.
# usage: tb/de25/airbustr_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs airbustr_top.sh first), AB_FRAMES (default 12), AB_RUNS
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/airbustr_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/airbustr_top/files" ] || sh tb/de25/airbustr_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' AirBuster_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|credits/|de25/rtl/)' "$T/airbustr_top/files" > "$O/de25.f"
sed -n 's/.*VERILOG_FILE *\([^ ]*\).*/\1/p' files.qip | tr -d '\r' | grep -E '^(rtl/|credits/)' | grep -vE 'rtl/(pll|pll/.*|airbustr_pll)\.' > "$O/de10.f"
printf "%s\n" credits/rtl/credits_overlay.sv credits/generated/credits_rom.sv >> "$O/de10.f"      # from credits/credits.qip
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
python3 -B -I tb/de25/airbustr_prog.py "$O/image.bin" 1
if [ "${1:-}" = --full ]; then IMAGE="'h220000"; else
	IMAGE="'h60000"
	for f in airbustr_loader; do
		sed "s/h220000/h060000/" rtl/$f.sv > "$O/$f.sv"
		cmp -s "rtl/$f.sv" "$O/$f.sv" && { echo "FAIL airbustr_emu: the size in $f was not found"; exit 1; }
		sed -i "s|^rtl/$f.sv\$|$O/$f.sv|" "$O/de25.f" "$O/de10.f"
	done
fi
# upstream's score buffer holds 40 of its 64 bytes; both builds take 32 words, or the DE10's would read words that do not exist
sed "s/_words\[0:19\]/_words[0:31]/; s/i<20;/i<32;/" rtl/airbustr_hiscore_hps_words.sv > "$O/words_de10.sv"
sed -i "s|^rtl/airbustr_hiscore_hps_words.sv\$|$O/words_de10.sv|" "$O/de10.f"
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module airbustr_emu_tb -I. -I"$T/airbustr_top" -Isys -Isys/de25 -Irtl \
		-Icredits/generated --Mdir "$O/$1" -o sim -DGAP="$GAP" -DIMAGE="$IMAGE" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/$1.f") tb/de25/airbustr_sdram_model.sv tb/de25/airbustr_emu_tb.sv AirBuster.sv $3 $S \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL airbustr_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" "sys/de25/de25_sdram_clk.sv"
cd "$O"
if [ "${1:-}" = --full ]; then
	de25/sim +rom=image.bin +rot=1 +frames=12 > full.log 2>&1 || true; grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
cd "$OLDPWD"; build de10 "-DLOCK=498 -DPHASE=6250" ""; cd "$O"
fail=0 F=${AB_FRAMES:-12}
for p in ${AB_RUNS:-0 01 02 1 2 3}; do      # rotation, then the effect: 1 HQ2x, 2 CRT 25%
	x=${p#?}; x=${x:-0} rot=${p%"${p#?}"}
	de25/sim +rom=image.bin +rot="$rot" +fx="$x" +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +rom=image.bin +rot="$rot" +fx="$x" +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:each frame (the framebuffer port)' 'WR:each 5000 words (the DDR writes)'; do
		grep "^${w%%:*} " "de25_$p.log" > a || true; grep "^${w%%:*} " "de10_$p.log" > b || true
		n=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$n" a > a1; head -n "$n" b > b1      # the last word may be under way
		if [ "${w%%:*}" = WR ] && [ "$rot" != 1 ] && [ "$rot" != 2 ]; then
			[ "$(cat a b | wc -l)" = 0 ] && echo "ok   run $p: no DDR writes" || { echo "FAIL run $p: DDR writes"; fail=1; }
		elif [ "$n" -gt 9 ] && cmp -s a1 b1; then echo "ok   run $p: DE25 and DE10 text alike, ${w#*:}: $n signatures"
		else echo "FAIL run $p: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de25/sim +rom=image.bin +rot=0 +bad=520 +frames=2 > bad.log 2>&1 || true
grep '^SIG' bad.log > c || true; grep '^SIG' de10_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "airbustr_emu: PASS" || { echo "airbustr_emu: FAIL"; exit 1; }
