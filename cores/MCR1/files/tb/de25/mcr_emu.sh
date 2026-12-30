#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core beside the DE10's text (mcr_emu_tb.sv): the machine, the picture, the sound and the turned picture in the
# DDR must agree signature for signature, in four settings; then one wrong byte of the program must show.
# The DE10 side: upstream's Arcade-<core>.sv with HPS_BUS as wide as this framework's, upstream's mcr1, sound board and dpram,
# and in mcr1 a clean form of the pause's clock gate (mcr_dpram_ref.py).
# usage: tb/de25/mcr_emu.sh   needs GHDL, Verilator 5, python3; env: DE25_TB_OUT, MCR_FRAMES (default 6), BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr_emu; mkdir -p "$O/de25" "$O/de10"; O=$(cd "$O" && pwd)
REV=$(basename ./*_DE25.qsf .qsf); NAME=${REV%_DE25}; SV=Arcade-$NAME.sv; TOP=$(echo "$NAME" | tr '[:upper:]' '[:lower:]')
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' "$REV.qsf")
sh tb/de25/mcr_vhdl.sh "$O/de25" "$TOP" > "$O/vhdl25.log" 2>&1 || { tail "$O/vhdl25.log"; echo "FAIL mcr_emu: the VHDL"; exit 1; }
UPSTREAM=1 sh tb/de25/mcr_vhdl.sh "$O/de10" "$TOP" > "$O/vhdl10.log" 2>&1 || { tail "$O/vhdl10.log"; echo "FAIL mcr_emu: upstream's VHDL"; exit 1; }
git show "${BASE:-master}:$SV" | sed 's/inout  \[48:0\] HPS_BUS/inout [383:0] HPS_BUS/' > "$O/de10/$SV"
grep -q '383:0\] HPS_BUS' "$O/de10/$SV" || { echo "FAIL mcr_emu: HPS_BUS was not found"; exit 1; }
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows black
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/de10/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/de10/video_mixer.sv")" = 6 ] || { echo "FAIL mcr_emu: video_mixer.sv's nets were not found"; exit 1; }
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
build() {   # NAME MACROS FILES...
	n=$1; m=$2; shift 2
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE -Wno-TIMESCALEMOD --timescale 1ps/1ps --top-module mcr_emu_tb -I. -I"$O" -Isys -Isys/de25 --Mdir "$O/$n/obj" -o sim \
		-DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $m "$@" tb/de25/mcr_emu_tb.sv \
		> "$O/$n.build" 2>&1 || { grep -A3 '%Error' "$O/$n.build" | head -30; echo "FAIL mcr_emu: $n does not build"; exit 1; }
}
CORE="rtl/spinner.sv rtl/pause.v"
# shellcheck disable=SC2086
build de25 "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" $S $CORE de25/rtl/pll.sv de25/rtl/ram_a5.sv de25/rtl/mcr_ram_a5.sv de25/rtl/mcr_rotate_a5.sv "$O/de25/$TOP.v" "$SV"
# shellcheck disable=SC2046,SC2086
build de10 "" $(printf '%s ' $S | sed "s|sys/video_mixer.sv|$O/de10/video_mixer.sv|") $CORE tb/de25/dpram_de10.sv "$O/de10/$TOP.v" "$O/de10/$SV"
fail=0 F=${MCR_FRAMES:-6}
python3 -B -I tb/de25/mcr_prog.py "$O" >/dev/null
cp "$O/rom.hex" "$O/de25/"; cp "$O/rom.hex" "$O/de10/"
run() {   # NAME args...
	n=$1; shift
	(cd "$O/de25" && ./obj/sim "$@" > "$n.log" 2>&1 || true) & q=$!
	(cd "$O/de10" && ./obj/sim "$@" > "$n.log" 2>&1 || true)
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|END|SAVE|PASS)' "$O/$b/$n.log" | sed "s/^/$b: /"
		grep -q '^PASS' "$O/$b/$n.log" || fail=1
		grep -E '^(SIG|SAVE|PIC|FB)' "$O/$b/$n.log" > "$O/$b/$n.sig" || true
	done
	if [ "$(grep -c ^SIG "$O/de25/$n.sig")" -gt 20 ] && cmp -s "$O/de25/$n.sig" "$O/de10/$n.sig"; then echo "ok   run $n: DE25 and DE10 text alike at all $(grep -c . "$O/de25/$n.sig") lines"
	else echo "FAIL run $n: the two texts run differently from: $(diff "$O/de25/$n.sig" "$O/de10/$n.sig" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
}
run turned +frames="$F"
run hq2x +frames="$F" +st=8
run flat +frames="$F" +st=2044 +mod=1
run pause +frames="$F" +pause
(cd "$O/de25" && ./obj/sim +frames=2 +bad=3 > bad.log 2>&1 || true)
grep '^SIG [1-9]' "$O/de25/bad.log" > "$O/c" || true; grep '^SIG [1-9]' "$O/de25/turned.sig" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   control: one wrong byte of the program changes the signature"; else echo "FAIL control: a wrong byte was not seen"; fail=1; fi
# a sound board that does not stop with the pause must show
sed 's/assign snd_ce = [a-z0-9_]*;/assign snd_ce = 1\x27b1;/' "$O/de25/$TOP.v" > "$O/f.v"
cmp -s "$O/f.v" "$O/de25/$TOP.v" && { echo "FAIL control: snd_ce was not found"; exit 1; }
mkdir -p "$O/fault"; cp "$O/rom.hex" "$O/fault/"
build fault "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" $S $CORE de25/rtl/pll.sv de25/rtl/ram_a5.sv de25/rtl/mcr_ram_a5.sv de25/rtl/mcr_rotate_a5.sv "$O/f.v" "$SV"
(cd "$O/fault" && ./obj/sim +frames="$F" +pause > pause.log 2>&1 || true)
grep -E '^(SIG|SAVE|PIC|FB)' "$O/fault/pause.log" > "$O/c" || true
if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/de25/pause.sig"; then echo "ok   control: a sound board that runs through the pause changes the signature"; else echo "FAIL control: the pause's enable was not seen"; fail=1; fi
# a turned picture with a line of dots missing must show
sed 's/p_wr   <= ~keep;/p_wr   <= ~keep \& (x != 11'"'"'d9);/' de25/rtl/mcr_rotate_a5.sv > "$O/r.sv"
cmp -s "$O/r.sv" de25/rtl/mcr_rotate_a5.sv && { echo "FAIL control: the writer's line was not found"; exit 1; }
build fault "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" $S $CORE de25/rtl/pll.sv de25/rtl/ram_a5.sv de25/rtl/mcr_ram_a5.sv "$O/r.sv" "$O/de25/$TOP.v" "$SV"
(cd "$O/fault" && ./obj/sim +frames="$F" > dots.log 2>&1 || true)
grep '^FB' "$O/fault/dots.log" > "$O/c" || true; grep '^FB' "$O/de25/turned.sig" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   control: dots missing in the DDR change the signature"; else echo "FAIL control: missing dots were not seen"; fail=1; fi
[ $fail = 0 ] && echo "mcr_emu: PASS" || { echo "mcr_emu: FAIL"; exit 1; }
