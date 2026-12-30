#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (dec8_emu_tb.sv, dec8_prog.py's made-up image): Arcade-DEC8.sv and everything under it, with the DE25 build's
# macros and files and as the DE10 project's text; the machine must run the same on every clock: Last Mission, Gondomania and SRD's boards,
# turned, with HQ2x, as it is with a CRT effect. Then one wrong ROM word must show. The comparison loads the block RAMs' parts and the
# start of each SDRAM part and finds the rest in the SDRAM; its DE25 build takes the DE10's two start-up refreshes, not eight, so that
# later refreshes fall on the same clocks. With --full the DE25 build alone, unchanged, loads a whole image.
# usage: tb/de25/dec8_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs dec8_top.sh first), D8_FRAMES (default 20), D8_RUNS
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/dec8_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/dec8_top/files" ] || sh tb/de25/dec8_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' DEC8_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|credits/|de25/rtl/)' "$T/dec8_top/files" > "$O/de25.f"
sed -n 's/.*VERILOG_FILE *\([^ ]*\).*/\1/p' files.qip | tr -d '\r' | grep -E '^(rtl/|credits/)' > "$O/de10.f"
printf "%s\n" credits/rtl/credits_overlay.sv credits/generated/credits_rom.sv >> "$O/de10.f"      # from credits/credits.qip
sort -u "$O/de10.f" -o "$O/de10.f"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/vendor/jt8051/jt8051.uc de25/rtl/jt8051_a5.hex rtl/vendor/jt65c02/deco222.uc "$O/"
for m in 0 1 2; do python3 -B -I tb/de25/dec8_prog.py "$O/image$m.bin" $m; done
# the DE10 build's RAMs as upstream's own text for Verilator has them (VERILATOR itself is off, sys/ has other uses of it)
for f in rtl/d8_dpram.sv rtl/vendor/hiscore/hiscore.v; do
	n=$O/de10_$(basename $f); sed 's/^`ifdef VERILATOR/`ifndef VERILATOR/' $f > "$n"; cmp -s $f "$n" && { echo "FAIL dec8_emu: no VERILATOR in $f"; exit 1; }
	sed -i "s|^$f\$|$n|" "$O/de10.f"
done
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not. The DE10
# build takes a copy with the three nets declared outside.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL dec8_emu: video_mixer.sv's nets were not found"; exit 1; }
sed "s/init_ref==3'd7/init_ref==3'd1/" rtl/d8_sdram.sv > "$O/d8_sdram_2ref.sv"
cmp -s rtl/d8_sdram.sv "$O/d8_sdram_2ref.sv" && { echo "FAIL dec8_emu: the start-up refreshes were not found"; exit 1; }
NREF=8; if [ "${1:-}" != --full ]; then NREF=2; sed -i "s|^rtl/d8_sdram.sv\$|$O/d8_sdram_2ref.sv|" "$O/de25.f"; fi
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module dec8_emu_tb -I. -I"$T/dec8_top" -Isys -Isys/de25 -Irtl \
		-Irtl/vendor/jt8051 -Irtl/vendor/jt65c02 -Icredits/generated --Mdir "$O/$1" -o sim -DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/$1.f") tb/de25/dec8_sdram_model.sv tb/de25/dec8_emu_tb.sv Arcade-DEC8.sv $3 $S \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL dec8_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DNREF=$NREF -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" "sys/de25/de25_sdram_clk.sv sys/video_mixer.sv"
cd "$O"      # the microcode is read from here
if [ "${1:-}" = --full ]; then
	de25/sim +rom=image1.bin +m=1 +all=1 +frames=20 > full.log 2>&1 || true; grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
cd "$OLDPWD"; build de10 "-DLOCK=402 -DPHASE=6250" "$O/video_mixer.sv"; cd "$O"
fail=0 F=${D8_FRAMES:-20}
for p in ${D8_RUNS:-0:0 1:0:nofile=1 2:0:mask=1 0:88:again=1 1:4014}; do      # a third field is one more argument of the bench; the machine, then the OSD's status bits: 88 CW and HQ2x, 4014 horizontal, CRT 25%, flipped
	m=${p%%:*} x=${p#*:} e=; case $x in *:*) e=${x#*:} x=${x%%:*};; esac; n=${m}_$x
	de25/sim +rom=image"$m".bin +m="$m" +opts="$x" ${e:++$e} +frames="$F" > "de25_$n.log" 2>&1 & q=$!
	de10/sim +rom=image"$m".bin +m="$m" +opts="$x" ${e:++$e} +frames="$F" > "de10_$n.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|END|PASS)' "${b}_$n.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$n.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:each frame (the framebuffer port)' 'WR:each 5000 words (the DDR writes)'; do
		grep "^${w%%:*} " "de25_$n.log" > a || true; grep "^${w%%:*} " "de10_$n.log" > b || true
		c=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$c" a > a1; head -n "$c" b > b1      # the last word may be under way
		if [ "${w%%:*}" = WR ] && [ $(( 0x$x & 4 )) != 0 ]; then
			[ "$(cat a b | wc -l)" = 0 ] && echo "ok   run $p: no DDR writes" || { echo "FAIL run $p: DDR writes"; fail=1; }
		elif [ "$c" -gt 9 ] && cmp -s a1 b1; then echo "ok   run $p: DE25 and DE10 text alike, ${w#*:}: $c signatures"
		else echo "FAIL run $p: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de25/sim +rom=image0.bin +m=0 +bad=57408 +frames=2 > bad.log 2>&1 || true      # E040, in the main CPU's program
grep '^SIG' bad.log > c || true; grep '^SIG' de10_0_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "dec8_emu: PASS" || { echo "dec8_emu: FAIL"; exit 1; }
