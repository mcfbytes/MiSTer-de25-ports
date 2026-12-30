#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (heavyunit_emu_tb.sv, heavyunit_prog.py's made-up image): HeavyUnit.sv and everything under it, with the DE25
# build's macros and files and as the DE10 project's text; the machine must run the same on every clock, as it is, turned and at 180 degrees.
# Then one wrong ROM word must show. The comparison loads the first 0x41000 bytes (the size in copies of the reader and the loader: the
# three programs and the 8051's) and finds the graphics in the SDRAM. With --full the DE25 build alone loads a whole image, the modules as they are.
# usage: tb/de25/heavyunit_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs heavyunit_top.sh first), HU_FRAMES (default 12), HU_RUNS
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/heavyunit_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/heavyunit_top/files" ] || sh tb/de25/heavyunit_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' HeavyUnit_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|credits/|de25/rtl/)' "$T/heavyunit_top/files" > "$O/de25.f"
sed -n 's/.*VERILOG_FILE *\([^ ]*\).*/\1/p' files.qip | tr -d '\r' | grep -E '^(rtl/|credits/)' | grep -vE 'rtl/(pll|pll/.*|heavyunit_pll)\.' > "$O/de10.f"
printf "%s\n" credits/rtl/credits_overlay.sv credits/generated/credits_rom.sv >> "$O/de10.f"      # from credits/credits.qip
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/cpu_vendor/jt8051/jt8051.uc de25/rtl/jt8051_a5.hex "$O/"
python3 -B -I tb/de25/heavyunit_prog.py "$O/image.bin" 1
if [ "${1:-}" = --full ]; then IMAGE="'h2C1000"; else
	IMAGE="'h41000"
	for f in heavyunit_loader heavyunit_ddr_image_reader; do
		sed "s/h2c1000/h041000/" rtl/$f.sv > "$O/$f.sv"
		cmp -s "rtl/$f.sv" "$O/$f.sv" && { echo "FAIL heavyunit_emu: the size in $f was not found"; exit 1; }
		sed -i "s|^rtl/$f.sv\$|$O/$f.sv|" "$O/de25.f" "$O/de10.f"
	done
fi
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module heavyunit_emu_tb -I. -I"$T/heavyunit_top" -Isys -Isys/de25 -Irtl -Irtl/cpu_vendor/jt8051 \
		-Icredits/generated --Mdir "$O/$1" -o sim -DGAP="$GAP" -DIMAGE="$IMAGE" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/$1.f") tb/de25/heavyunit_sdram_model.sv tb/de25/heavyunit_emu_tb.sv HeavyUnit.sv $3 $S \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL heavyunit_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" "sys/de25/de25_sdram_clk.sv"
cd "$O"      # the 8051's microcode is read from here
if [ "${1:-}" = --full ]; then
	de25/sim +rom=image.bin +rot=1 +frames=12 > full.log 2>&1 || true; grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
cd "$OLDPWD"; build de10 "-DLOCK=498 -DPHASE=6250" ""; cd "$O"
fail=0 F=${HU_FRAMES:-12}
for p in ${HU_RUNS:-0 1 2 3}; do
	de25/sim +rom=image.bin +rot="$p" +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +rom=image.bin +rot="$p" +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:each frame (the framebuffer port)' 'WR:each 5000 words (the DDR writes)'; do
		grep "^${w%%:*} " "de25_$p.log" > a || true; grep "^${w%%:*} " "de10_$p.log" > b || true
		n=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$n" a > a1; head -n "$n" b > b1      # the last word may be under way
		if [ "$n" -gt 9 ] && cmp -s a1 b1; then echo "ok   rotation $p: DE25 and DE10 text alike, ${w#*:}: $n signatures"
		else echo "FAIL rotation $p: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de25/sim +rom=image.bin +rot=0 +bad=520 +frames=2 > bad.log 2>&1 || true
grep '^SIG' bad.log > c || true; grep '^SIG' de10_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "heavyunit_emu: PASS" || { echo "heavyunit_emu: FAIL"; exit 1; }
