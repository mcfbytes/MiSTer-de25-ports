#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (bigfight_emu_tb.sv): platform/BigFight.sv and everything under it, with the DE25 build's macros and as the
# DE10 text, on a made-up image, score entry and score file; the machine must run the same. Then one wrong ROM word must show.
# 64 KB of the image go through the loader, the rest is put into the SDRAM; with --full the DE25 build alone loads all 8 MB.
# usage: tb/de25/bigfight_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs bigfight_top.sh first), BIGFIGHT_FRAMES (default 10)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/bigfight_emu; mkdir -p "$O/rtl/fx68k"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/bigfight_top/files" ] || sh tb/de25/bigfight_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' BigFight_DE25.qsf)
# shellcheck disable=SC2046
set -- "${1:-}" $(grep -v '^#' de25/core_mhz | grep -o '@[0-9]*ps' | tr -d '@ps')
grep -E '^(rtl|platform/rtl|donors)/' "$T/bigfight_top/files" > "$O/files"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp platform/rtl/fx68k/*.mem "$O/"; cp platform/rtl/fx68k/*.mem "$O/rtl/fx68k/"     # the DE25 text's path and the DE10's
# Verilator takes no Z in a register: the DE10 text gets an enable beside its data, set and cleared where it writes the word and the Z
sed -e 's/^reg \[15:0\] dq_drive;/reg [15:0] dq_drive; reg dq_oe = 0;/' -e 's/^assign SDRAM_DQ = dq_drive;/assign SDRAM_DQ = dq_oe ? dq_drive : 16'"'"'hzzzz;/' \
	-e "s/dq_drive <= 16'bZ;/dq_oe <= 0;/" -e 's/dq_drive <= saved_data;/begin dq_drive <= saved_data; dq_oe <= 1; end/' rtl/bigfight_sdram_ctrl.sv > "$O/bigfight_sdram_ctrl.sv"
[ "$(diff rtl/bigfight_sdram_ctrl.sv "$O/bigfight_sdram_ctrl.sv" | grep -c '^>')" = 4 ] || { echo "FAIL bigfight_emu: the controller's DE10 text was not found"; exit 1; }
# nor two kinds of assignment to the fields of an unpacked struct: packed in the copy, as this board's text has it
sed 's/^typedef struct {/typedef struct packed {/' platform/rtl/fx68k/fx68k.sv > "$O/fx68k.sv"
sed "s|^rtl/bigfight_sdram_ctrl.sv\$|$O/bigfight_sdram_ctrl.sv|; s|^platform/rtl/fx68k/fx68k.sv\$|$O/fx68k.sv|" "$O/files" > "$O/files10"
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside, as upstream's own copy of the file had them.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL bigfight_emu: video_mixer.sv's nets were not found"; exit 1; }
build() {   # NAME FILELIST MACROS FILES SYS-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module bigfight_emu_tb -I. -I"$T/bigfight_top" -Isys -Isys/de25 -Iplatform/rtl/fx68k \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DPHASE="$PH" -DCAP="$PC" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 \
		-DBIGFIGHT_CPU_RECOVERY=1 -DBIGFIGHT_EMPTY_E0=1 $3 $(cat "$O/$2") tb/de25/bigfight_sdram_model.sv tb/de25/bigfight_emu_tb.sv platform/BigFight.sv $4 $5 \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL bigfight_emu: $1 does not build"; exit 1; }
}
PH=$2 PC=$3
# BIGFIGHT_RAM_X: a block RAM read that the device leaves undefined gives a wrong word. __ICARUS__ chooses the DE10 text's own RAM models
build de25 files "-DLOCK=400 -DBIGFIGHT_RAM_X=1 -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" \
	"de25/rtl/pll.sv de25/rtl/bigfight_ram_a5.sv sys/de25/de25_sdram_clk.sv" "$S"
if [ "$1" = --full ]; then
	cd "$O"; de25/sim +rot=0 +frames=5 +size=8388608 > full.log 2>&1 || true
	grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
build de10 files10 "-DLOCK=5540 -D__ICARUS__=1" "" "$(printf %s "$S" | sed "s|sys/video_mixer.sv|$O/video_mixer.sv|")"
cd "$O"      # the CPU's microcode files are read from here
fail=0 F=${BIGFIGHT_FRAMES:-10}
for p in 0 1; do
	de25/sim +rot=$p +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +rot=$p +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|PIC|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	grep '^SIG' "de25_$p.log" > a || true; grep '^SIG' "de10_$p.log" > b || true
	if [ "$(grep -c . a)" -gt 20 ] && cmp -s a b; then echo "ok   run $p: DE25 and DE10 text alike at all $(grep -c . a) signatures, the last at clock $(tail -n 1 a | cut -d' ' -f2)"
	else echo "FAIL run $p: the two texts run differently from: $(diff a b | head -3 | tr '\n' ' ')"; fail=1; fi
done
de25/sim +rot=1 +bad=5243904 +frames=2 > bad.log 2>&1 || true            # 0x500400, the first word that the main CPU runs
grep '^SIG' bad.log > c || true; head -n "$(grep -c . c)" b > d || true
if [ -s c ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
de25/sim +nowait=1 > nowait.log 2>&1 || true
if grep -q '^FAIL' nowait.log; then echo "ok   control: a player that does not look at WAIT: $(grep -m1 '^FAIL' nowait.log)"; else echo "FAIL control: WAIT not looked at, and nothing was seen"; fail=1; fi
[ $fail = 0 ] && echo "bigfight_emu: PASS" || { echo "bigfight_emu: FAIL"; exit 1; }
