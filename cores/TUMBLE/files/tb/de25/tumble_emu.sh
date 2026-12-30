#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core with a made-up image, as this board's build and as the DE10 text: alike on every clock (de25/NOTES.md, Checks).
# usage: tb/de25/tumble_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs tumble_top.sh first), TUMBLE_FRAMES (default 10),
# TUMBLE_RUNS (profile:turn, hexadecimal profile)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/tumble_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/tumble_top/files" ] || sh tb/de25/tumble_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' TUMBLE_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|de25/rtl/)' "$T/tumble_top/files" | grep -v 'de25/rtl/pll\.sv' > "$O/de25.f"
echo de25/rtl/pll.sv >> "$O/de25.f"
grep '^rtl/' "$O/de25.f" > "$O/de10n.f"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
cp rtl/tumble/*.hex rtl/fx68k/*.mem "$O/"
copied() { cmp -s "$1" "$O/$(basename "$1")" && { echo "FAIL tumble_emu: nothing changed in the copy of $1"; exit 1; }; sed -i "s|^$1\$|$O/$(basename "$1")|" "$O/$2.f"; }
# Verilator has no register that holds Z: the DE10 build's controller takes the same tri-state with its enable apart
f=rtl/jtframe/sdram/jtframe_sdram64.v
sed -E 's/^reg  \[15:0\] dq_pad;/reg [15:0] dq_pad; reg dq_oe = 0;/; s/^assign sdram_dq = dq_pad;/assign sdram_dq = dq_oe ? dq_pad : 16'"'"'hzzzz;/; s/^    dq_pad <= wr_cycle \? .*/    dq_pad <= prog_en ? prog_din : din; dq_oe <= wr_cycle;/' $f > "$O/jtframe_sdram64.v"
[ "$(diff $f "$O/jtframe_sdram64.v" | grep -c '^>')" = 3 ] || { echo "FAIL tumble_emu: the DE10 text's tri-state was not found"; exit 1; }
copied $f de10n
# both builds: the PIC's and the Z80's registers without their "#1", which costs Verilator most of its time
for b in de25 de10n; do for f in rtl/tumble/pic16c5x/PIC16C5x.v rtl/tv80/tv80_core.v; do sed 's/<= *#1 /<= /' $f > "$O/$(basename $f)"; copied $f $b; done; done
cp "$O/de10n.f" "$O/de10o.f"
# the old word: upstream's two RAM files as they are. The new word: the same with the written word on the writing port
R=rtl/jtframe/ram
sed 's/qq\([01]\) <= mem\[addr[01]_m\];/qq\1 <= we\1_m ? data\1_m : mem[addr\1_m];/' $R/jtframe_dual_ram.v > "$O/jtframe_dual_ram.v"
sed 's/q_m <= mem\[addr_m\];/q_m <= we_m ? data_m : mem[addr_m];/' $R/jtframe_ram.v > "$O/jtframe_ram.v"
copied $R/jtframe_dual_ram.v de10n; copied $R/jtframe_ram.v de10n
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL tumble_emu: video_mixer.sv's nets were not found"; exit 1; }
M=$(grep -vE '^-DMISTER_|^-DDE25_' "$T/tumble_top/defs" | tr '\n' ' ')
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module tumble_emu_tb -I. -I"$T/tumble_top" -Isys -Isys/de25 $(cat "$T/tumble_top/inc") \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 $M -DMISTER_FB=1 $2 \
		rtl/tumble/tumble_profiles.sv $(grep -v tumble_profiles "$O/$1.f") tb/de25/tumble_sdram_strict.v tb/de25/tumble_emu_tb.sv $3 ${4:-$S} \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL tumble_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DMISTER_DE25_DDRAM_LL=1" "sys/de25/de25_sdram_clk.sv"
if [ "${1:-}" = --full ]; then
	cd "$O"; de25/sim +full +cfg=1 +frames=9 > full.log 2>&1 || true; grep -E '^(SCORE|FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
for b in de10n de10o; do build $b "-DLOCK=402 -DPHASE=5555" "" "$(printf %s "$S" | sed "s|sys/video_mixer.sv|$O/video_mixer.sv|")"; done
cd "$O"
fail=0 F=${TUMBLE_FRAMES:-10}
for p in ${TUMBLE_RUNS:-01:0 01:1 01:3 02:0 05:0 10:0 20:0 22:2 30:0 40:0}; do
	c=${p%:*} t=${p#*:} l=$(echo "$p" | tr : _)
	q=""; for b in de25 de10n; do $b/sim +cfg="$c" +rot="$t" +frames="$F" > "${b}_$l.log" 2>&1 & q="$q $!"; done
	for j in $q; do wait "$j" || true; done
	for b in de25 de10n; do
		grep -E '^(SCORE|FAIL|LOST|CHIP|END|PASS)' "${b}_$l.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$l.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:the framebuffer port' 'WR:each 5000 words (the DDR writes)'; do
		[ "$t${w%%:*}" != 0WR ] || continue                                  # a picture that is not turned writes nothing
		grep "^${w%%:*} " "de25_$l.log" > a || true; grep "^${w%%:*} " "de10n_$l.log" > b || true
		n=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$n" a > a1; head -n "$n" b > b1      # the last word may be under way
		if [ "$n" -gt 7 ] && cmp -s a1 b1; then echo "ok   profile $c, turn $t: DE25 and DE10 text alike, ${w#*:}: $n signatures"
		else echo "FAIL profile $c, turn $t: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de10o/sim +cfg=01 +frames="$F" > de10o.log 2>&1 & q=$!
de25/sim +cfg=01 +bad=1050 +frames=2 > bad.log 2>&1 || true          # a byte of the program's first turn
wait $q || true
grep '^SIG' de25_01_0.log > a || true; grep '^SIG' de10o.log > b || true
awk 'NR==FNR{a[FNR]=$3 " " $4; v[FNR]=$5; next} {n++; if (a[FNR]!=$3 " " $4) m++; if (v[FNR]!=$5) p++} END{printf "note the old word on a writing port: %d signatures, buses and sound differ in %d, the picture in %d\n", n, m, p}' a b
grep '^SIG' bad.log > c || true; grep '^SIG' de10n_01_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "tumble_emu: PASS" || { echo "tumble_emu: FAIL"; exit 1; }
