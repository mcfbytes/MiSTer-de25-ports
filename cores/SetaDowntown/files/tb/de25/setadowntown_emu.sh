#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (setadowntown_emu_tb.sv, setadowntown_prog.py's made-up image): SetaDowntown.sv and everything under it, with the DE25 build's macros
# and files and as the DE10 project's text; the machine must run the same on every clock: DownTown's board (loaded as bytes), Caliber 50's
# with the save file and HQ2x, Thundercade's with its two FM chips. Each has the 65C02 (a netlist of its VHDL) running a program beside
# the 68000's. Then one wrong ROM word must show. The comparison loads the first 128 KB and finds the rest in the SDRAM. With --full the
# DE25 build alone, unchanged, copies the whole image of 6.5 MB from the DDR and every word is looked at.
# usage: tb/de25/setadowntown_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs setadowntown_top.sh first), SETA_FRAMES (default 9), SETA_RUNS
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/setadowntown_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/setadowntown_top/files" ] || sh tb/de25/setadowntown_top.sh
V="$T/setadowntown_top/t65.v"
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' SetaDowntown_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|de25/rtl/)' "$T/setadowntown_top/files" > "$O/de25.f"
sed -n 's/^[^#]*VERILOG_FILE *\([^ ]*\).*/\1/p' files.qip | tr -d '\r' | grep '^rtl/' | grep -v 'rtl/pll\|issp_probe\|[.]vhd' > "$O/de10.f"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
# the comparison's loader copies 128 KB, both texts alike
if [ "${1:-}" != --full ]; then
	sed "s/wire \[27:0\] ldr_length = .*/wire [27:0] ldr_length = 28'h20000; wire [27:0] ldr_whole = {2'd0, layout_g ? BASE_SUB_G + 26'h008_0000 :/" rtl/memory/seta_sdram_top.sv > "$O/seta_sdram_top.sv"
	cmp -s rtl/memory/seta_sdram_top.sv "$O/seta_sdram_top.sv" && { echo "FAIL setadowntown_emu: the loader's length was not found"; exit 1; }
	sed -i "s|^rtl/memory/seta_sdram_top.sv\$|$O/seta_sdram_top.sv|" "$O/de25.f" "$O/de10.f"
fi
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not. The DE10
# build takes a copy with the three nets declared outside. In screen_rotate_two.sv it wants initial values outside the block.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL setadowntown_emu: video_mixer.sv's nets were not found"; exit 1; }
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module setadowntown_emu_tb -I. -I"$T/setadowntown_top" -Isys -Isys/de25 -Irtl/cpu/fx68k -Itb/de25 \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DPHASE="$PH" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/$1.f") tb/de25/setadowntown_sdram_model.sv tb/de25/setadowntown_emu_tb.sv SetaDowntown.sv "$V" $3 $S \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL setadowntown_emu: $1 does not build"; exit 1; }
}
image() { [ -s "$O/chip$1.bin" ] || python3 -B -I tb/de25/setadowntown_prog.py "$O/image$1.bin" "$O/chip$1.bin" "$1"; }
build de25 "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" "sys/de25/de25_sdram_clk.sv sys/video_mixer.sv"
rm -f "$O"/image*.bin "$O"/chip*.bin
mkdir -p "$O/rtl/cpu/fx68k"; cp rtl/cpu/fx68k/*.mem "$O/rtl/cpu/fx68k/"      # the CPU's microcode, where its text looks for it
if [ "${1:-}" = --full ]; then
	image 0; cd "$O"
	de25/sim +rom=image0.bin +chip=chip0.bin +g=0 +all=1 +frames=8 > full.log 2>&1 || true; grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
build de10 "" "$O/video_mixer.sv tb/de25/setadowntown_altera.sv"
fail=0 F=${SETA_FRAMES:-9}
for p in ${SETA_RUNS:-0:0:bytes=1 7:100000000000 8:8000000000000000}; do      # the game, the OSD's status bits, one more argument
	g=${p%%:*} x=${p#*:} e=; case $x in *:*) e=${x#*:} x=${x%%:*};; esac; n=${g}_$x
	image "$g"; cd "$O"
	de25/sim +rom=image"$g".bin +chip=chip"$g".bin +g="$g" +opt="$x" ${e:++$e} +frames="$F" > "de25_$n.log" 2>&1 & q=$!
	de10/sim +rom=image"$g".bin +chip=chip"$g".bin +g="$g" +opt="$x" ${e:++$e} +frames="$F" > "de10_$n.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|END|PASS)' "${b}_$n.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$n.log" || fail=1
	done
	grep -E '^(SIG|SAVED)' "de25_$n.log" > a || true; grep -E '^(SIG|SAVED)' "de10_$n.log" > b || true
	if [ "$(grep -c . a)" -gt 20 ] && cmp -s a b; then echo "ok   run $p: DE25 and DE10 text alike at all $(grep -c . a) signatures: buses, picture, sound"
	else echo "FAIL run $p: the two texts run differently from: $(diff a b | head -4 | tr '\n' ' ')"; fail=1; fi
	cd "$OLDPWD"
done
image 0; cd "$O"
de25/sim +rom=image0.bin +chip=chip0.bin +g=0 +opt=0 +bytes=1 +bad=1010 +frames=2 > bad.log 2>&1 || true
grep '^SIG' bad.log > c || true; grep '^SIG' de10_0_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "setadowntown_emu: PASS" || { echo "setadowntown_emu: FAIL"; exit 1; }
