#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core beside the DE10's text (mcr_emu_tb.sv): the machine, the picture, the sound and the turned picture in the
# DDR must agree signature for signature, for every kind of game the core has; then planted faults must show.
# The DE10 side: upstream's Arcade-<core>.sv with HPS_BUS as wide as this framework's, upstream's VHDL, dpram and
# sdram.sv (its inout reg and its altddio_out rewritten for the simulator), with a chip of its own.
# usage: tb/de25/mcr_emu.sh [runs|controls]   needs GHDL, Verilator 5, python3; env: DE25_TB_OUT, MCR_FRAMES (default 5; two more for a turned picture), BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr_emu; mkdir -p "$O/de25" "$O/de10"; O=$(cd "$O" && pwd)
REV=$(basename ./*_DE25.qsf .qsf); NAME=${REV%_DE25}; SV=Arcade-$NAME.sv; TOP=$(echo "$NAME" | tr '[:upper:]' '[:lower:]')
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' "$REV.qsf")
sh tb/de25/mcr_vhdl.sh "$O/de25" "$TOP" > "$O/vhdl25.log" 2>&1 || { tail "$O/vhdl25.log"; echo "FAIL mcr_emu: the VHDL"; exit 1; }
UPSTREAM=1 sh tb/de25/mcr_vhdl.sh "$O/de10" "$TOP" > "$O/vhdl10.log" 2>&1 || { tail "$O/vhdl10.log"; echo "FAIL mcr_emu: upstream's VHDL"; exit 1; }
git show "${BASE:-master}:$SV" | sed 's/inout  \[48:0\] HPS_BUS/inout [383:0] HPS_BUS/; /\.video_blankn(),/d' > "$O/de10/$SV"   # a port that mcr3mono.vhd has not, left open
grep -qE '383:0\] HPS_BUS|sys/emu_ports.vh' "$O/de10/$SV" || { echo "FAIL mcr_emu: HPS_BUS was not found"; exit 1; }
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows black
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/de10/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/de10/video_mixer.sv")" = 6 ] || { echo "FAIL mcr_emu: video_mixer.sv's nets were not found"; exit 1; }
git show "${BASE:-master}:rtl/sdram.sv" | tr -d '\r' > "$O/de10/sdram.sv"
python3 -I - "$O/de10/sdram.sv" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
def sub(pat, new, n=1):
    global t
    t, k = re.subn(pat, new, t, flags=re.S)
    assert k == n, (pat, k)
sub(r'altddio_out\s*#\(.*?sdramclk_ddr\s*\(.*?\);', 'assign SDRAM_CLK = !clk;')
sub(r'inout\s+reg \[15:0\] SDRAM_DQ', 'inout [15:0] SDRAM_DQ')
sub(r'assign SDRAM_nCS\b', "reg [15:0] dq10; reg dq10_oe = 0;\nassign SDRAM_DQ = dq10_oe ? dq10 : 16'bz;\nassign SDRAM_nCS")
sub(r"SDRAM_DQ <= 16'bZ;", 'dq10_oe <= 0;')
sub(r'SDRAM_DQ <= (din_latch[^;]*);', r'begin dq10 <= \1; dq10_oe <= 1; end', 2)
open(sys.argv[1], 'w').write(t)
PY
FB=; grep -q '"MISTER_FB=1"' "$REV.qsf" && FB=-DMISTER_FB=1
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
build() {   # NAME MACROS FILES...
	n=$1; m=$2; shift 2
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE -Wno-TIMESCALEMOD --timescale 1ps/1ps --top-module mcr_emu_tb -I. -I"$O" -Isys -Isys/de25 --Mdir "$O/$n/obj" -o sim \
		-DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 $FB "-D$D" $m "$@" tb/de25/mcr_emu_tb.sv \
		> "$O/$n.build" 2>&1 || { grep -A3 '%Error' "$O/$n.build" | head -30; echo "FAIL mcr_emu: $n does not build"; exit 1; }
}
# the 68000's nanocode struct packed, for Verilator alone, which wants it so
[ ! -d rtl/FX68K ] || sed 's/typedef struct {/typedef struct packed {/' rtl/FX68K/fx68k.sv > "$O/fx68k.sv"
SDRAM="rtl/sdram.sv"; ROT="de25/rtl/mcr_rotate_a5.sv"; DDR=de25/rtl/mcr3_ddr_a5.sv
case $NAME in
MCR3)       D=EMU_MCR3; CORE="rtl/wave_sound.sv rtl/ddram.sv"; A5="$ROT $DDR" ;;
MCR3Mono)   D=EMU_MONO; CORE="$O/fx68k.sv rtl/FX68K/fx68kAlu.sv rtl/FX68K/uaddrPla.sv"; A5= ;;
MCR3Scroll) D=EMU_SCROLL; CORE="$O/fx68k.sv rtl/FX68K/fx68kAlu.sv rtl/FX68K/uaddrPla.sv"; A5="$ROT" ;;
*) echo "FAIL mcr_emu: $NAME is not known"; exit 1 ;;
esac
CORE="$CORE rtl/spinner.sv tb/de25/mcr3_sdram_model.sv"
build25() {   # NAME: the DE25 build with $SDRAM and $A5
	# shellcheck disable=SC2086
	build "$1" "-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1" $S $CORE de25/rtl/pll.sv de25/rtl/ram_a5.sv "$SDRAM" sys/de25/de25_sdram_clk.sv \
		de25/rtl/mcr_ram_a5.sv $A5 "$O/de25/$TOP.v" "$O/de25/steer.v" "$SV"
}
P=${1:-all}   # runs, or after them controls: two halves for a machine that limits the time
[ "$P" = controls ] || build25 de25
# shellcheck disable=SC2046,SC2086
[ "$P" = controls ] || build de10 "" $(printf '%s ' $S | sed "s|sys/video_mixer.sv|$O/de10/video_mixer.sv|") $CORE tb/de25/dpram_de10.sv "$O/de10/sdram.sv" "$O/de10/$TOP.v" "$O/de10/steer.v" "$O/de10/$SV"
fail=0 F=${MCR_FRAMES:-5}
for d in de25 de10 fault; do mkdir -p "$O/$d"; [ ! -d rtl/FX68K ] || cp rtl/FX68K/*.mem "$O/$d/"; done
run() {   # NAME KIND args...
	n=$1 k=$2; shift 2
	set -- "+rom=$O/$k.hex" "+size=$(python3 -B -I tb/de25/mcr3_prog.py "$k" "$O/$k.hex")" "$@"
	[ ! -f "$O/$k.hex.wav" ] || set -- "$@" "+wav=$O/$k.hex.wav"
	(cd "$O/de25" && ./obj/sim "$@" > "$n.log" 2>&1 || true) & q=$!
	(cd "$O/de10" && ./obj/sim "$@" > "$n.log" 2>&1 || true)
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|END|SAVE|PASS)' "$O/$b/$n.log" | sed "s/^/$b: /"
		grep -q '^PASS' "$O/$b/$n.log" || fail=1
		grep -E '^(SIG|SAVE|PIC|FB|MUS)' "$O/$b/$n.log" > "$O/$b/$n.sig" || true
	done
	if [ "$(grep -c ^SIG "$O/de25/$n.sig")" -gt 20 ] && cmp -s "$O/de25/$n.sig" "$O/de10/$n.sig"; then echo "ok   run $n: DE25 and DE10 text alike at all $(grep -c . "$O/de25/$n.sig") lines"
	else echo "FAIL run $n: the two texts run differently from: $(diff "$O/de25/$n.sig" "$O/de10/$n.sig" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
	if [ "$k" = journey ]; then                            # the music's samples: none more than 8 clocks (200 ns) from the DE10 text's
		x=$(for b in de25 de10; do grep '^PCM' "$O/$b/$n.log" | awk -v b=$b '{print b, $2, $3}'; done | awk '$1 == "de25" {a[$2] = $3; next} {d = a[$2] - $3; if (d < 0) d = -d; if (!($2 in a)) d = 999; if (d > m) m = d; if (d) k++; n++} END {print n + 0, k + 0, m + 0}')
		set -- $x
		if [ "$1" -gt 500 ] && [ "$3" -le 8 ]; then echo "ok   run $n: $1 samples of music, $2 of them at another clock, by $3 clocks at most"; else echo "FAIL run $n: the music's samples: $x"; fail=1; fi
	fi
}
control() {   # RUN KIND TEXT DIR args...: another signature than RUN's
	n=$1 k=$2 x=$3 d=$4; shift 4
	set -- "+rom=$O/$k.hex" "+size=$(grep -c . "$O/$k.hex")" "$@"
	[ ! -f "$O/$k.hex.wav" ] || set -- "$@" "+wav=$O/$k.hex.wav"
	(cd "$O/$d" && ./obj/sim "+frames=$CF" "$@" > ctl.log 2>&1 || true)
	grep -E '^(SIG|FB|MUS)' "$O/$d/ctl.log" > "$O/c" || true; grep -E '^(SIG|FB|MUS)' "$O/de25/$n.sig" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
	if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   control: $x changes the signature"; else echo "FAIL control: $x was not seen"; fail=1; fi
}
plant() {   # FILE SED: a copy with a fault in it, $O/p.sv
	sed "$2" "$1" > "$O/p.sv"; ! cmp -s "$O/p.sv" "$1" || { echo "FAIL control: the line for a fault in $1 was not found"; exit 1; }
}
CF=3   # frames of a control; the turned picture is whole in the DDR from the fifth on
LATE='s/sd_din <= dq_cap;/dq_cap2 <= dq_cap; sd_din <= dq_cap2;/; s/^\([[:space:]]*\)reg \[15:0\] dq_cap;/reg [15:0] dq_cap, dq_cap2;/'
DOTS='s/p_wr   <= ~keep;/p_wr   <= ~keep \& (x != 11'"'"'d9);/'
runs() { case $NAME in
MCR3)
	run tapper mcr3 +frames="$F" +mod=0
	run timber mcr3 +frames="$F" +mod=1 +st=2044
	run dotron mcr3 +frames="$F" +mod=2 +st=88
	run journey journey +frames=$((F + 2)) +mod=3
	run journey_hq2x journey +frames=$((F + 2)) +mod=3 +st=8 ;;
MCR3Mono)
	run rampage sg +frames="$F" +mod=0
	run sarge tcs +frames="$F" +mod=1 +st=2044
	run powerdrive sg +frames="$F" +mod=2 +st=8
	run maxrpm tcs +frames="$F" +mod=3
	run demderby tcs +frames="$F" +mod=4
	run stargrds sg +frames="$F" +mod=5 +st=2C0 ;;
MCR3Scroll)
	run spyhunt scroll +frames=$((F + 2)) +mod=0
	run spyhunt_lamps scroll +frames=$((F + 2)) +mod=0 +st=608
	run turbotag scroll +frames="$F" +mod=1 +st=2C44
	run crater scroll +frames="$F" +mod=2 ;;
esac; }
controls() { case $NAME in
MCR3)
	control tapper mcr3 "one wrong byte of the program" de25 +mod=0 +bad=3
	control tapper mcr3 "one wrong byte of the sound program" de25 +mod=0 +bad=57347
	A=$A5; plant "$ROT" "$DOTS"; A5="$O/p.sv $DDR"; build25 fault; CF=6; control journey journey "a line of dots missing in the DDR" fault +mod=3; CF=3
	plant $DDR 's/DDRAM_ADDR     <= q_v ? q_addr/DDRAM_ADDR     <= q_v ? q_addr ^ 29'"'"'d1/'; A5="$ROT $O/p.sv"; build25 fault; control journey journey "music from the wrong word" fault +mod=3
	A5=$A; K=$SV; plant "$SV" "s/+ {1'b0,audio_l}/+ 17'd0/"; SV="$O/p.sv"; build25 fault; SV=$K; control journey journey "a mix without the effects" fault +mod=3
	A5=$A ;;
MCR3Mono)
	control rampage sg "one wrong byte of the program" de25 +mod=0 +bad=3
	control rampage sg "one wrong byte of the 68000's program" de25 +mod=0 +bad=393729
	control sarge tcs "one wrong byte of the 6809's program" de25 +mod=1 +st=2044 +bad=262145 ;;
MCR3Scroll)
	control spyhunt scroll "one wrong byte of the program" de25 +mod=0 +bad=3
	control spyhunt scroll "one wrong byte of the sound program" de25 +mod=0 +bad=57347
	control spyhunt scroll "one wrong byte of the 68000's program" de25 +mod=0 +bad=66049
	A=$A5; plant "$ROT" "$DOTS"; A5="$O/p.sv"; build25 fault; CF=6; control spyhunt scroll "a line of dots missing in the DDR" fault +mod=0; CF=3
	A5=$A ;;
esac
# read data taken one clock late: the sound program, the sprites and, in MCR3Scroll, the main program come from the SDRAM
plant rtl/sdram.sv "$LATE"; grep -q "sd_din <= dq_cap2;" "$O/p.sv"; SDRAM="$O/p.sv"; build25 fault
case $NAME in
MCR3)       control tapper mcr3 "read data a clock late" fault +mod=0 ;;
MCR3Mono)   control rampage sg "read data a clock late" fault +mod=0 ;;
MCR3Scroll) control spyhunt scroll "read data a clock late" fault +mod=0 ;;
esac }
[ "$P" = controls ] || runs
[ "$P" = runs ] || controls
[ $fail = 0 ] && echo "mcr_emu: PASS" || { echo "mcr_emu: FAIL"; exit 1; }
