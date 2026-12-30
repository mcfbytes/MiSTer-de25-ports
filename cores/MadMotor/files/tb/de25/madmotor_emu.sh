#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core with a made-up image, as this board's build and as the DE10 text: alike on every clock (de25/NOTES.md, Checks).
# usage: tb/de25/madmotor_emu.sh [--full]   env: DE25_TB_OUT (default tb/out/de25; runs madmotor_top.sh first), MADMOTOR_FRAMES (default 10),
# MADMOTOR_RUNS (options:turn; b is Bandit, c CRT Adjust)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; O=$T/madmotor_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); T=$(cd "$T" && pwd)
[ -s "$T/madmotor_top/files" ] || sh tb/de25/madmotor_top.sh
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' MadMotor_DE25.qsf)
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
grep -E '^(rtl/|donors/|de25/rtl/)' "$T/madmotor_top/files" | grep -v 'de25/rtl/pll\.sv' > "$O/de25.f"
echo de25/rtl/pll.sv >> "$O/de25.f"
grep -E '^(rtl|donors)/' "$O/de25.f" > "$O/de10n.f"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_freezer.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv"
cp ./*.hex ./*.mem donors/bandit-audio/*/*.uc "$O/"
copied() { cmp -s "$1" "$O/$(basename "$1")" && { echo "FAIL madmotor_emu: nothing changed in the copy of $1"; exit 1; }; sed -i "s|^$1\$|$O/$(basename "$1")|" "$O/$2.f"; }
# Verilator has no register that holds Z: the DE10 build's controller takes the same tri-state with its enable apart
f=rtl/memory/jtframe_sdram64.v
sed -E 's/^reg  \[15:0\] dq_pad;/reg [15:0] dq_pad; reg dq_oe = 0;/; s/^assign sdram_dq = dq_pad;/assign sdram_dq = dq_oe ? dq_pad : 16'"'"'hzzzz;/; s/^    dq_pad <= wr_cycle \? .*/    dq_pad <= prog_en ? prog_din : din; dq_oe <= wr_cycle;/' $f > "$O/jtframe_sdram64.v"
[ "$(diff $f "$O/jtframe_sdram64.v" | grep -c '^>')" = 3 ] || { echo "FAIL madmotor_emu: the DE10 text's tri-state was not found"; exit 1; }
copied $f de10n
# the bench drives hps_io's whole link in both builds; the DE10 text of its wrapper passes 46 bits of it
f=rtl/framework/madmotor_hps_io.sv
sed '/^`else/,/^`endif/s/\[45:0\]/[383:0]/' $f > "$O/madmotor_hps_io.sv"
copied $f de10n
echo rtl/madmotor_sdram_clock.sv >> "$O/de10n.f"
# Verilator gives an input declared tri0 a 0 where the parent drives a 1: the DE10 build takes these ports as plain inputs
for f in $(grep -lw 'input *tri0' $(cat "$O/de10n.f") /dev/null); do sed 's/input\( *\)tri0/input\1wire/' "$f" > "$O/$(basename "$f")"; copied "$f" de10n; done
cp "$O/de10n.f" "$O/de10o.f"
# the old word: upstream's two RAM files as they are. The new word: the same with the written word on the writing port
for f in rtl/memory/madmotor_dual_ram.v donors/Arcade-ActFancer_MiSTer/jtframe/hdl/ram/jtframe_dual_ram.v; do
	sed 's/qq\([01]\) <= mem\[addr[01]\];/qq\1 <= we\1 ? data\1 : mem[addr\1];/' $f > "$O/$(basename $f)"
	copied $f de10n
done
M=$(grep -vE '^-DMISTER_|^-DDE25_' "$T/madmotor_top/defs" | tr '\n' ' ')
build() {   # NAME MACROS MORE-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ps/1ps --top-module madmotor_emu_tb -I. -I"$T/madmotor_top" -Isys -Isys/de25 $(cat "$T/madmotor_top/inc") \
		--Mdir "$O/$1" -o sim -DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 $M -DMISTER_FB=1 $2 \
		$(cat "$O/$1.f") "$T/madmotor_top/huc.v" MadMotor.sv tb/de25/madmotor_sdram_strict.v tb/de25/madmotor_emu_tb.sv $3 ${4:-$S} \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL madmotor_emu: $1 does not build"; exit 1; }
}
build de25 "-DLOCK=400 -DPHASE=$PH -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 " "sys/de25/de25_sdram_clk.sv"
if [ "${1:-}" = --full ]; then
	cd "$O"; de25/sim +full +frames=5 > full.log 2>&1 || true; grep -E '^(FAIL|LOAD|DDR|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit
fi
for b in de10n de10o; do build $b "-DLOCK=402 -DPHASE=8333" ""; done
cd "$O"
fail=0 F=${MADMOTOR_FRAMES:-10}
for p in ${MADMOTOR_RUNS:-:0 :1 :3 c:0 b:0 b:3}; do
	c=${p%:*} t=${p#*:} l=$(echo "$p" | tr : _); o=""; case $c in b) o=+bandit;; c) o=+crt=103;; esac      # H-Size and H-Position one step off
	q=""; for b in de25 de10n; do $b/sim $o +rot="$t" +frames="$F" > "${b}_$l.log" 2>&1 & q="$q $!"; done
	for j in $q; do wait "$j" || true; done
	for b in de25 de10n; do
		grep -E '^(FAIL|DDR|CHIP|END|PASS)' "${b}_$l.log" | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$l.log" || fail=1
	done
	for w in 'SIG:every clock (buses, picture, sound)' 'FB:the framebuffer port' 'WR:each 5000 words (the DDR writes)'; do
		[ "$t${w%%:*}" != 0WR ] || continue                                  # a picture that is not turned writes nothing
		grep "^${w%%:*} " "de25_$l.log" > a || true; grep "^${w%%:*} " "de10n_$l.log" > b || true
		n=$( { wc -l < a; wc -l < b; } | sort -n | head -1); head -n "$n" a > a1; head -n "$n" b > b1      # the last word may be under way
		if [ "$n" -gt 7 ] && cmp -s a1 b1; then echo "ok   run $c, turn $t: DE25 and DE10 text alike, ${w#*:}: $n signatures"
		else echo "FAIL run $c, turn $t: ${w#*:}: the two texts differ from: $(diff a1 b1 | head -3 | tr '\n' ' ')"; fail=1; fi
	done
done
de10o/sim +frames="$F" > de10o.log 2>&1 & q=$!
de25/sim +bad=1050 +frames=2 > bad.log 2>&1 || true          # a byte of the program's start
wait $q || true
grep '^SIG' de25__0.log > a || true; grep '^SIG' de10o.log > b || true
awk 'NR==FNR{a[FNR]=$3 " " $4; v[FNR]=$5; next} {n++; if (a[FNR]!=$3 " " $4) m++; if (v[FNR]!=$5) p++} END{printf "note the old word on a writing port: %d signatures, buses and sound differ in %d, the picture in %d\n", n, m, p}' a b
grep '^SIG' bad.log > c || true; grep '^SIG' de10n__0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && [ -s d ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "madmotor_emu: PASS" || { echo "madmotor_emu: FAIL"; exit 1; }
