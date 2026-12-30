#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (thunderjaws_emu_tb.sv): Template.sv and everything under it, with the DE25 build's macros and as
# the DE10 text, on a made-up image, score entry and save file; the machine must run the same. Then one wrong ROM word must show.
# usage: tb/de25/thunderjaws_emu.sh   env: DE25_TB_OUT (default tb/out/de25; runs thunderjaws_top.sh first), TJ_FRAMES (default 10)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/thunderjaws_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/thunderjaws_top/t65.v" ] && [ -s "$T/thunderjaws_top/files" ] || sh tb/de25/thunderjaws_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' ThunderJaws_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|donors/)' "$T/thunderjaws_top/files" > "$O/files"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/cpu/fx68k/*.mem "$O/"
build() {   # NAME MACROS FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module thunderjaws_emu_tb -I. -I"$T/thunderjaws_top" -Isys -Isys/de25 -Irtl/cpu/fx68k \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DPHASE="$PH" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/files") tb/de25/thunderjaws_sdram_model.sv tb/de25/thunderjaws_emu_tb.sv Template.sv $3 $S "$T/thunderjaws_top/t65.v" \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL thunderjaws_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DMISTER_DE25_DDRAM_LL=1" "de25/rtl/pll.sv de25/rtl/thunderjaws_sdp.sv sys/de25/de25_sdram_clk.sv"
build de10 "-DLOCK=402" ""
cd "$O"      # the CPU's microcode files are read from here
fail=0 F=${TJ_FRAMES:-10}
for p in 0 1; do
	de25/sim +rot=$p +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +rot=$p +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|PIC|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	grep '^SIG' "de25_$p.log" > a || true; grep '^SIG' "de10_$p.log" > b || true
	if [ "$(grep -c . a)" -gt 20 ] && cmp -s a b; then echo "ok   rotation $p: DE25 and DE10 text alike at all $(grep -c . a) signatures, the last at clock $(tail -n 1 a | cut -d' ' -f2)"
	else echo "FAIL rotation $p: the two texts run differently from: $(diff a b | head -3 | tr '\n' ' ')"; fail=1; fi
done
de25/sim +rot=0 +bad=512 +frames=2 > bad.log 2>&1 || true
grep '^SIG [1-9]' bad.log > c || true; grep '^SIG [1-9]' b | head -n "$(grep -c . c)" > d || true      # the running machine alone
if [ -s c ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "thunderjaws_emu: PASS" || { echo "thunderjaws_emu: FAIL"; exit 1; }
