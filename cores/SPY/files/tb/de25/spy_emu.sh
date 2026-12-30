#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core with a made-up image, as this board's build and as the DE10 text: alike on every clock (de25/NOTES.md, Checks).
# usage: tb/de25/spy_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs spy_top.sh first), SPY_FRAMES (default 12), SPY_RUNS
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/spy_emu; mkdir -p "$O/rtl/video"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/spy_top/files" ] || sh tb/de25/spy_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' SPY_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|de25/rtl/)' "$T/spy_top/files" > "$O/de25.f"
# the DE10 project's list, less the PLL; the credits' ROM without its altsyncram (spy_ram.sh compares the two)
sed -n 's/.*VERILOG_FILE *"\{0,1\}\([^" ]*\).*/\1/p' files.qip | tr -d '\r' | grep '^rtl/' | grep -vE '(pll|spy_pll|pll_0002|credits_rom)\.s*v$' > "$O/de10n.f"
echo de25/rtl/credits_rom.sv >> "$O/de10n.f"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/video/*.hex "$O/rtl/video/"
python3 -B -I tb/de25/spy_prog.py "$O/image.bin" 1
if [ "${1:-}" = --full ]; then IMAGE="'h230100"; else
	IMAGE="'h28400"
	sed "s/h230100/h028400/g" rtl/framework/spy_download.sv > "$O/spy_download.sv"
	[ "$(grep -c h028400 "$O/spy_download.sv")" = 3 ] || { echo "FAIL spy_emu: the loader's size was not found"; exit 1; }
	sed -i "s|^rtl/framework/spy_download.sv\$|$O/spy_download.sv|" "$O/de25.f" "$O/de10n.f"
fi
# the old word: upstream's two RAM files as they are. The new word: the same with the written word on the writing port
cp "$O/de10n.f" "$O/de10o.f"
R=rtl/vendor/jtframe_ram
sed 's/qq\([01]\) <= mem\[addr[01]_m\];/qq\1 <= we\1_m ? data\1_m : mem[addr\1_m];/' $R/jtframe_dual_ram.v > "$O/jtframe_dual_ram.v"
sed 's/q_m \( *\)<= mem\[addr_m\];/q_m \1<= we_m ? data_m : mem[addr_m];/' $R/jtframe_ram.v > "$O/jtframe_ram.v"
for f in jtframe_dual_ram jtframe_ram; do
	cmp -s $R/$f.v "$O/$f.v" && { echo "FAIL spy_emu: the read in $f.v was not found"; exit 1; }
	sed -i "s|^$R/$f.v\$|$O/$f.v|" "$O/de10n.f"
done
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL spy_emu: video_mixer.sv's nets were not found"; exit 1; }
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module spy_emu_tb -I. -I"$T/spy_top" -Isys -Isys/de25 -Irtl -Irtl/framework \
		-Irtl/framework/credits --Mdir "$O/$1" -o sim -DGAP="$GAP" -DIMAGE="$IMAGE" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 \
		-DSPY_GAME_STATE=1 -DSPY_SOUND_INTEGRATED=1 -DSPY_HISCORE_VALIDATED=1 $2 \
		$(cat "$O/$1.f") tb/de25/spy_sdram_strict.v tb/de25/spy_emu_tb.sv SPY.sv $3 ${4:-$S} \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL spy_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DMISTER_DE25_DDRAM_LL=1" "sys/de25/de25_sdram_clk.sv"
if [ "${1:-}" = --full ]; then
	cd "$O"; de25/sim +rom=image.bin +rot=1 +frames=10 > full.log 2>&1 || true; grep -E '^(FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
for b in de10n de10o; do build $b "-DLOCK=402 -DPHASE=5208" "" "$(printf %s "$S" | sed "s|sys/video_mixer.sv|$O/video_mixer.sv|")"; done
cd "$O"
fail=0 F=${SPY_FRAMES:-12}
for p in ${SPY_RUNS:-0 1 2 3}; do
	q=""; for b in de25 de10n; do $b/sim +rom=image.bin +rot="$p" +frames="$F" > "${b}_$p.log" 2>&1 & q="$q $!"; done
	for j in $q; do wait "$j" || true; done
	for b in de25 de10n; do
		grep -E '^(FAIL|TIME|CHIP|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:the framebuffer port' 'WR:each 5000 words (the DDR writes)'; do
		[ "$p${w%%:*}" != 0WR ] || continue                                  # a picture that is not turned writes nothing
		grep "^${w%%:*} " "de25_$p.log" > a || true; grep "^${w%%:*} " "de10n_$p.log" > b || true
		n=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$n" a > a1; head -n "$n" b > b1      # the last word may be under way
		if [ "$n" -gt 7 ] && cmp -s a1 b1; then echo "ok   rotation $p: DE25 and DE10 text alike, ${w#*:}: $n signatures"
		else echo "FAIL rotation $p: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de10o/sim +rom=image.bin +rot=0 +frames="$F" > de10o.log 2>&1 & q=$!
de25/sim +rom=image.bin +rot=0 +bad=33000 +frames=2 > bad.log 2>&1 || true
wait $q || true
grep '^SIG' de25_0.log > a || true; grep '^SIG' de10o.log > b || true
awk 'NR==FNR{a[FNR]=$3 " " $4; v[FNR]=$5; next} {n++; if (a[FNR]!=$3 " " $4) m++; if (v[FNR]!=$5) p++} END{printf "note the old word on a writing port: %d signatures, buses and sound differ in %d, the picture in %d\n", n, m, p}' a b
grep '^SIG' bad.log > c || true; grep '^SIG' de10n_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "spy_emu: PASS" || { echo "spy_emu: FAIL"; exit 1; }
