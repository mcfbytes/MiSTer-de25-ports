#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (smashtv_emu_tb.sv, smashtv_prog.py's made-up ROMs), both games: emu and everything under it with the DE25
# build's macros and as the DE10 text. The main CPU's bus, blitter, frame buffer and SDRAM handshakes, the 6809's bus, sound and picture must
# be the same on every clock of the core, from the first. Then one wrong ROM word and planted faults must show.
# usage: tb/de25/smashtv_emu.sh [smashtv|totcarn]...   (Verilator 5; runs smashtv_top.sh first)   env: DE25_TB_OUT, STV_FRAMES (default 4)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$T"; T=$(cd "$T" && pwd); fail=0
[ $# -gt 0 ] || set -- smashtv totcarn
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside, as upstream's own copy of the file had them.
mkdir -p "$T/smashtv_emu"
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$T/smashtv_emu/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$T/smashtv_emu/video_mixer.sv")" = 6 ] || { echo "FAIL smashtv_emu: video_mixer.sv's nets were not found"; exit 1; }
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
build() {   # NAME MACROS FILES SYS-FILES
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module smashtv_emu_tb -I. -I"$O" -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" -DPHASE="$PH" $D -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 $2 \
		$3 tb/de25/smashtv_sdram_model.sv tb/de25/smashtv_emu_tb.sv $4 \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL smashtv_emu: $1 does not build"; exit 1; }
}
DE25="-DLOCK=400 -DMISTER_DE25=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1"
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
for game in "$@"; do
	case $game in smashtv) R=SmashTV_DE25; D="-DTOT=0 -DHEAD=16 -DPROGB=262144"; SND=rtl/snd/williams_cvsd.sv;; totcarn) R=TotalCarnage_DE25; D="-DTOT=1 -DHEAD=0 -DPROGB=524288"; SND=rtl/snd/williams_adpcm.sv;; *) echo "FAIL no game $game"; exit 1;; esac
	O=$T/smashtv_emu/$game; mkdir -p "$O"; printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
	[ -s "$T/smashtv_top_$R/files" ] || sh tb/de25/smashtv_top.sh $R
	GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' $R.qsf)
	F=$(grep -E '^(rtl/|ext_snd/|Arcade-)' "$T/smashtv_top_$R/files" | tr '\n' ' ')
	F5="$F de25/rtl/pll.sv de25/rtl/a5_slot_ram.sv sys/de25/de25_sdram_clk.sv"
	python3 -I tb/de25/smashtv_prog.py "$O/a" "$game" 1; python3 -I tb/de25/smashtv_prog.py "$O/b" "$game" 2
	build de25 "$DE25" "$F5" "$S"
	# E falls 6809 inputs and all on one edge of the core's clock there: the DE10 side takes D and nRESET as they were before it, as the
	# DE25 text does. On the chip that race has no constraint (de25/NOTES.md, "6809")
	sed 's/\.D(cpu_din)/.D(din_t)/; s/\.nRESET(cpu_nreset)/.nRESET(nreset_t)/; s/^  mc6809e u_cpu ($/  wire [7:0] din_t; wire nreset_t; assign #6000 din_t = cpu_din; assign #6000 nreset_t = cpu_nreset;\n&/' "$SND" > "$O/snd10.sv"
	[ "$(grep -o '[a-z]*_t\b' "$O/snd10.sv" | grep -c .)" = 6 ] || { echo "FAIL smashtv_emu: the 6809's pins were not found"; exit 1; }
	build de10 "-DLOCK=408" "$(echo "$F" | sed "s|$SND |$O/snd10.sv |")" "$(printf %s "$S" | sed "s|sys/video_mixer.sv|$T/smashtv_emu/video_mixer.sv|")"
	for p in "a 0 0" "b 8 1"; do     # the second seed with HQ2x, its images put into the chip but for their start
		n=${p%% *}; q=${p#* }; a="+rom=$O/$n +st=${q% *} +quick=${q#* } +frames=${STV_FRAMES:-4}"
		# shellcheck disable=SC2086
		"$O/de25/sim" $a > "$O/de25_$n.log" 2>&1 & q=$!
		# shellcheck disable=SC2086
		"$O/de10/sim" $a > "$O/de10_$n.log" 2>&1 || true
		wait $q || true
		for b in de25 de10; do
			grep -E '^(FAIL|CHIP|PIC|END|PASS)' "$O/${b}_$n.log" | sed "s/^/$game $n $b: /"
			grep -q '^PASS' "$O/${b}_$n.log" || fail=1
			grep '^SIG' "$O/${b}_$n.log" > "$O/$b.sig" || true
		done
		if [ "$(grep -c . "$O/de25.sig")" -gt 10 ] && cmp -s "$O/de25.sig" "$O/de10.sig"; then echo "ok   $game $n: DE25 and DE10 text alike at all $(grep -c . "$O/de25.sig") signatures, the last at clock $(tail -n 1 "$O/de25.sig" | cut -d' ' -f2)"
		else echo "FAIL $game $n: the texts run differently from: $(diff "$O/de25.sig" "$O/de10.sig" | head -4 | tr '\n' ' ')"; fail=1; fi
	done
	seen() {   # NAME WHAT: does LOG differ from the DE10 text's run
		grep '^SIG' "$O/$1.log" > "$O/c" || true; grep '^SIG' "$O/ref.log" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
		if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   $game $1: $2, seen from clock $(diff "$O/c" "$O/d" | sed -n 2p | cut -d' ' -f3)"; else echo "FAIL $game $1: $2 was not seen"; fail=1; fi
	}
	a="+rom=$O/a +quick=1 +frames=2"
	# shellcheck disable=SC2086
	"$O/de10/sim" $a > "$O/ref.log" 2>&1 || true
	# shellcheck disable=SC2086
	"$O/de25/sim" $a +bad=100 > "$O/bad.log" 2>&1 || true; seen bad "one wrong word of the program"
	while IFS='~' read -r n file what expr; do
		sed -E "$expr" "$file" > "$O/$n.sv"
		if cmp -s "$file" "$O/$n.sv"; then echo "FAIL fault $n changes nothing"; fail=1; continue; fi
		build fault "$DE25" "$(echo "$F5" | sed "s|$file |$O/$n.sv |")" "$S"
		# shellcheck disable=SC2086
		"$O/fault/sim" $a > "$O/$n.log" 2>&1 < /dev/null || true; seen "$n" "$what"
	done <<-EOF
	mixed~de25/rtl/a5_slot_ram.sv~the picture port reads the other port's write of the same clock~s/: mq\[g\*W \+: W\];/: (same \&\& aw[g]) ? ad[g*W +: W] : mq[g*W +: W];/
	e_late~$SND~the 6809 a clock late~s@ce_e = \(ephase == EDIV/2 - 1\)@ce_e = (ephase == EDIV/2)@
	cmos~rtl/smashtv_core.sv~the CMOS RAM takes a wide write's high half to the low half's word~s/cmos_wa  = pw2_cmos \? cmos_wi2 : cmos_wi/cmos_wa  = cmos_wi/
	EOF
done
[ $fail = 0 ] && echo "smashtv_emu: PASS" || { echo "smashtv_emu: FAIL"; exit 1; }
