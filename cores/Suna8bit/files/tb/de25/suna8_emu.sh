#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (suna8_emu_tb.sv): Suna8bit.sv and everything under it, with the DE25 build's macros and as
# the DE10 text, each on Super Ranger's and on Brick Zone's image size with made-up data; the machine must run the same.
# usage: tb/de25/suna8_emu.sh   env: DE25_TB_OUT (default tb/out/de25; runs suna8_top.sh first), SUNA8_FRAMES (default 4)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/suna8_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/suna8_top/t80.v" ] && [ -s "$T/suna8_top/files" ] || sh tb/de25/suna8_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Suna8bit_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|third_party/)' "$T/suna8_top/files" > "$O/files"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
build() {   # NAME MACROS FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 4 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module suna8_emu_tb -I. -I"$T/suna8_top" -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" -DPHASE="$PH" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $2 \
		$(cat "$O/files") tb/de25/suna8_sdram_model.sv tb/de25/suna8_emu_tb.sv Suna8bit.sv $3 $S "$T/suna8_top/t80.v" \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL suna8_emu: $1 does not build"; exit 1; }
}
build de25 "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DMISTER_DE25_DDRAM_LL=1" "de25/rtl/pll.sv sys/de25/de25_sdram_clk.sv"
build de10 "" ""
fail=0
for p in 1 5; do
	"$O/de25/sim" +P=$p +frames="${SUNA8_FRAMES:-4}" > "$O/de25_$p.log" 2>&1 & q=$!
	"$O/de10/sim" +P=$p +frames="${SUNA8_FRAMES:-4}" > "$O/de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|PIC|END|PASS)' "$O/${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "$O/${b}_$p.log" || fail=1
	done
	grep '^SIG' "$O/de25_$p.log" > "$O/a" || true; grep '^SIG' "$O/de10_$p.log" > "$O/b" || true
	if [ -s "$O/a" ] && cmp -s "$O/a" "$O/b"; then echo "ok   profile $p: DE25 and DE10 text alike at all $(grep -c . "$O/a") signatures, the last at clock $(tail -1 "$O/a" | cut -d' ' -f2)"
	else echo "FAIL profile $p: the two texts run differently from: $(diff "$O/a" "$O/b" | head -3 | tr '\n' ' ')"; fail=1; fi
done
"$O/de25/sim" +P=5 +bad=70000 > "$O/bad.log" 2>&1 || true
grep '^PASS\|^FAIL' "$O/bad.log" | sed 's/^/control: /'; grep -q '^PASS a wrong' "$O/bad.log" || fail=1
[ $fail = 0 ] && echo "suna8_emu: PASS" || { echo "suna8_emu: FAIL"; exit 1; }
