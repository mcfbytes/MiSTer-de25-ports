#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (xybots_emu_tb.sv): Arcade-Xybots.sv and everything under it, with the DE25 build's macros and as
# the DE10 text, on a made-up image and save file; the machine must run the same. Then one wrong ROM word must show.
# usage: tb/de25/xybots_emu.sh   env: DE25_TB_OUT (default tb/out/de25; runs xybots_top.sh first), XY_FRAMES (default 8)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/xybots_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/xybots_top/t65.v" ] && [ -s "$T/xybots_top/files" ] || sh tb/de25/xybots_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Xybots_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^rtl/' "$T/xybots_top/files" > "$O/files"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/lib/fx68k/*.mem "$O/"
# Verilator takes the fields of a structure from different blocks only when it is packed: a copy for the DE10 side
mkdir -p "$O/de10fx"; sed "s/^typedef struct {/typedef struct packed {/" rtl/lib/fx68k/fx68k.sv > "$O/de10fx/fx68k.sv"
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL xybots_emu: video_mixer.sv's nets were not found"; exit 1; }
build() {   # NAME MACROS FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module xybots_emu_tb -I. -I"$T/xybots_top" -Isys -Isys/de25 -Irtl/lib/fx68k \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DPHASE="$PH" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(sed "s|^rtl/lib/fx68k/fx68k.sv\$|$O/de10fx/fx68k.sv|" "$O/files") tb/de25/xybots_sdram_model.sv tb/de25/xybots_emu_tb.sv Arcade-Xybots.sv $3 ${4:-$S} "$T/xybots_top/t65.v" \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL xybots_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DMISTER_DE25_DDRAM_LL=1" "de25/rtl/pll.sv de25/rtl/xybots_sdp.sv sys/de25/de25_sdram_clk.sv"
build de10 "-DLOCK=402" "sys/de25/de25_sdram_clk.sv" "$(printf %s "$S" | sed "s|sys/video_mixer.sv|$O/video_mixer.sv|")"
cd "$O"      # the CPU's microcode files are read from here
fail=0 F=${XY_FRAMES:-8}
for p in 0 1; do
	de25/sim +flip=$p +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +flip=$p +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|PIC|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	grep '^SIG' "de25_$p.log" > a || true; grep '^SIG' "de10_$p.log" > b || true
	if [ "$(grep -c . a)" -gt 20 ] && cmp -s a b; then echo "ok   flip $p: DE25 and DE10 text alike at all $(grep -c . a) signatures, the last at clock $(tail -n 1 a | cut -d' ' -f2)"
	else echo "FAIL flip $p: the two texts run differently from: $(diff a b | head -3 | tr '\n' ' ')"; fail=1; fi
done
de25/sim +flip=0 +bad=1028 +frames=2 > bad.log 2>&1 || true
grep '^SIG [1-9]' bad.log > c || true; grep '^SIG [1-9]' b | head -n "$(grep -c . c)" > d || true      # the running machine alone
if [ -s c ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "xybots_emu: PASS" || { echo "xybots_emu: FAIL"; exit 1; }
