#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (narc_emu_tb.sv, narc_prog.py's made-up ROMs): emu and everything under it with the DE25 build's macros and as
# the DE10 text with upstream's own video modules (git: master). The main CPU's bus, blitter, frame buffer and SDRAM handshakes, both 6809s'
# buses, sound and picture before the video modules must be the same on every clock of the core, from the first; the pixels after them the
# same in every picture. The CMOS RAM is loaded and saved. Then one wrong ROM word and planted faults must show.
# usage: tb/de25/narc_emu.sh   (Verilator 5; runs narc_top.sh first)   env: DE25_TB_OUT, NARC_FRAMES (default 6), NARC_BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$T/narc_emu"; T=$(cd "$T" && pwd); fail=0
O=$T/narc_emu; mkdir -p "$O/up"; printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/math.sv"
V5="sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/arcade_video.v"; V10=
for f in $V5; do git show "${NARC_BASE:-master}:$f" > "$O/up/${f#sys/}"; V10="$V10 $O/up/${f#sys/}"; done
build() {   # NAME MACROS FILES SYS-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module narc_emu_tb -I. -I"$O" -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" -DPHASE="$PH" -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 $2 \
		$3 tb/de25/narc_sdram_model.sv tb/de25/narc_emu_tb.sv $4 \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL narc_emu: $1 does not build"; exit 1; }
}
DE25="-DLOCK=400 -DMISTER_DE25=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1"
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' NARC_DE25.qsf)
SND=rtl/snd/narc_sound.sv
[ -s "$T/narc_top_NARC_DE25/files" ] || sh tb/de25/narc_top.sh
F=$(grep -E '^(rtl/|ext_snd/|Arcade-)' "$T/narc_top_NARC_DE25/files" | tr '\n' ' ')
F5="$F de25/rtl/pll.sv de25/rtl/a5_slot_ram.sv sys/de25/de25_sdram_clk.sv"
python3 -I tb/de25/narc_prog.py "$O/a" 1; python3 -I tb/de25/narc_prog.py "$O/b" 2
build de25 "$DE25" "$F5" "$S $V5"
# E falls and the 6809s' inputs change on one edge of the core's clock there: the DE10 side takes D and nRESET as they were before it, as the
# DE25 text does. On the chip that race is a matter of routing (de25/NOTES.md, "6809")
sed 's/\.D(mdi)/.D(mdi_t)/; s/\.D(sdi)/.D(sdi_t)/; s/\.E(cpu_e), \.Q(cpu_q)/.E(e_t), .Q(q_t)/; s/\.nRESET(cpu_nreset)/.nRESET(nreset_t)/; s/^  mc6809e u_master ($/  reg [7:0] mdi_t, sdi_t; reg nreset_t; always @(posedge clk) begin mdi_t <= mdi; sdi_t <= sdi; nreset_t <= cpu_nreset; end reg e_t, q_t; always @(negedge clk) begin e_t <= cpu_e; q_t <= cpu_q; end\n&/' "$SND" > "$O/snd10.sv"
[ "$(grep -o '(mdi_t)\|(sdi_t)\|(nreset_t)\|(e_t)\|(q_t)' "$O/snd10.sv" | grep -c .)" = 8 ] || { echo "FAIL narc_emu: the 6809s' pins were not found"; exit 1; }
build de10 "-DLOCK=408" "$(echo "$F" | sed "s|$SND |$O/snd10.sv |") rtl/video/crt_adjust.sv" "$S $V10"
FR=${NARC_FRAMES:-6}
# the second seed with "CRT 25%", so with the scandoubler; both with the most of their images put into the chip. Both start in the one of the
# pixel enable's three places in which upstream's text shows a picture (+skew=1)
for p in "a 0 +save=1" "b 10 "; do
	n=${p%% *}; q=${p#* }; a="+rom=$O/$n +st=${q% *} +quick=1 +frames=$FR ${q#* }"
	# shellcheck disable=SC2086
	"$O/de25/sim" $a > "$O/de25_$n.log" 2>&1 & q=$!
	# shellcheck disable=SC2086
	"$O/de10/sim" $a > "$O/de10_$n.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|PIC|END|SAVE|PASS)' "$O/${b}_$n.log" | sed "s/^/$n $b: /"
		grep -q '^PASS' "$O/${b}_$n.log" || fail=1
		grep '^SIG' "$O/${b}_$n.log" > "$O/$b.sig" || true
		grep '^PIC' "$O/${b}_$n.log" | sed 's/, sync.*,//' > "$O/$b.pic" || true
	done
	if [ "$(grep -c . "$O/de25.sig")" -gt 10 ] && cmp -s "$O/de25.sig" "$O/de10.sig"; then echo "ok   $n: DE25 and DE10 text alike at all $(grep -c . "$O/de25.sig") signatures, the last at clock $(tail -n 1 "$O/de25.sig" | cut -d' ' -f2)"
	else echo "FAIL $n: the texts run differently from: $(diff "$O/de25.sig" "$O/de10.sig" | head -4 | tr '\n' ' ')"; fail=1; fi
	[ $n = a ] || continue                 # upstream's scandoubler gives 256 pixels a line at its 24 MHz: nothing to compare with
	if [ "$(grep -c . "$O/de25.pic")" -ge "$((FR - 1))" ] && cmp -s "$O/de25.pic" "$O/de10.pic"; then echo "ok   $n: the pixels at VGA_* alike in $(grep -c . "$O/de25.pic") pictures"
	else echo "FAIL $n: the pictures differ"; fail=1; fi
done
cp "$O/de25_a.log" "$O/k1.log"
for k in 0 2; do
	for b in de25 de10; do "$O/$b/sim" +rom="$O/a" +quick=1 +frames=4 +skew=$k > "$O/$b.k" 2>&1 || true; done
	grep '^PIC [123]' "$O/de25.k" | sed 's/, sync.*,//' > "$O/x"; grep '^PIC [123]' "$O/k1.log" | sed 's/, sync.*,//' > "$O/y"
	if grep -q '^PASS' "$O/de25.k" && [ -s "$O/x" ] && cmp -s "$O/x" "$O/y"; then echo "ok   reset ends $k clocks on: the same pictures; upstream's text: $(sed -n 's/.*pixels, \(.* changes\).*/\1/p' "$O/de10.k" | tail -n 1)"
	else echo "FAIL reset ends $k clocks on: another picture"; fail=1; fi
done
# the whole images through the loader and the board's own mirrors
"$O/de25/sim" +rom="$O/a" +frames=2 > "$O/full.log" 2>&1 || true
grep -E '^(FAIL|CHIP|END)' "$O/full.log" | cut -c1-120
if grep -q '^PASS' "$O/full.log"; then echo "ok   every byte of the images through the loader"; else echo "FAIL the full load"; fail=1; fi
seen() {   # NAME WHAT: does LOG differ from the DE10 text's run
	grep '^SIG' "$O/$1.log" > "$O/c" || true; grep '^SIG' "$O/ref.log" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
	if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   $1: $2, seen from clock $(diff "$O/c" "$O/d" | sed -n 2p | cut -d' ' -f3)"; else echo "FAIL $1: $2 was not seen"; fail=1; fi
}
a="+rom=$O/a +quick=1 +frames=3"
# shellcheck disable=SC2086
"$O/de10/sim" $a > "$O/ref.log" 2>&1 || true
# shellcheck disable=SC2086
"$O/de25/sim" $a +bad=100 > "$O/bad.log" 2>&1 || true; seen bad "one wrong word of the program"
while IFS='~' read -r n file what expr; do
	sed -E "$expr" "$file" > "$O/$n.sv"
	if cmp -s "$file" "$O/$n.sv"; then echo "FAIL fault $n changes nothing"; fail=1; continue; fi
	build fault "$DE25" "$(echo "$F5" | sed "s|$file |$O/$n.sv |")" "$S $V5"
	# shellcheck disable=SC2086
	"$O/fault/sim" $a > "$O/$n.log" 2>&1 < /dev/null || true; seen "$n" "$what"
done <<-EOF
e_late~$SND~the 6809s a clock late~s%assign ce_e = eq_tick && \(eq_phase == 2'd1\) && !reseed;%reg ce_l; always @(posedge clk) ce_l <= eq_tick \&\& (eq_phase == 2'd1); assign ce_e = ce_l;%
cache~rtl/smashtv_vram.sv~the erase engine's cache read at the present address, a clock late~s/cache_ra = \{eline_next\[0\], ecol_next\[8:4\]\}/cache_ra = {erase_line[0], erase_col[8:4]}/
line~rtl/smashtv_vram.sv~the picture's line taken from the wrong lane~s/serial_lane <= scan_idx\[3:0\];/serial_lane <= scan_idx[3:0] ^ 4'd1;/
EOF
[ $fail = 0 ] && echo "narc_emu: PASS" || { echo "narc_emu: FAIL"; exit 1; }
