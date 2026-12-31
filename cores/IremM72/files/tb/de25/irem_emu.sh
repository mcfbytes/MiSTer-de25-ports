#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core beside the DE10's text (irem_emu_tb.sv), a made-up M72 board (irem_prog.py).
#   lock    at each rate of the Video Timing option the DE25's text and upstream's, both with the DE25's SDRAM controller, agree on every
#           clock: both CPUs' buses, the sound chip's enable, the picture, the sound, the savestate and the turned picture in the DDR
#   own     upstream's with its own controller, whose refreshes fall elsewhere: the same whole pictures, at 55 Hz those before the savestate
#   rates   the DE25's text alone, at this board's slower DDR, the rate changed five times in the running machine: the frame's length, the sound's pitch, the program's
#           sum of its own ROM, the SDRAM's limits, the turned picture; and a savestate saved and loaded
#   faults  each must be seen (irem_sdram.sh plants those of the pins' timing, dq_keep among them)
# usage: tb/de25/irem_emu.sh [lock|own|rates|faults]   (PART=1 to 4: only those arms) needs Verilator 5, python3, binutils for i386, git; env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
P=${1:-lock}; PART=${PART:-1234}
RUNS=; for x in 1:r55 2:r50 3:r57 4:r60; do case $PART in *${x%:*}*) RUNS="$RUNS ${x#*:}" ;; esac; done
O=${DE25_TB_OUT:-tb/out/de25}/irem_emu_${P}; [ $PART = 1234 ] || O=${O}_$PART; mkdir -p "$O"; O=$(cd "$O" && pwd); BASE=${BASE:-master}
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' IremM72_DE25.qsf)
python3 -B -I tb/de25/irem_prog.py "$O" $([ "$P" != own ] || echo calm) > /dev/null
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v sys/video_freak.sv sys/iir_filter.v sys/de25/de25_sdram_clk.sv"
F=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\]$/de25\/\2/p' de25/files_de25.qip | sed 's|^de25/\.\./||' | grep -v '^sys/')
rm -rf "$O/up"; mkdir -p "$O/up"
git archive "$BASE" rtl Arcade-IremM72.sv | tar -x -C "$O/up"
# upstream's sprite engine stops for good when its data comes in the clock of a line change (de25/NOTES.md): the DE25 text's line, here too
python3 -I - "$O/up/rtl/sprite.sv" <<'PY'
import re, sys
t = open(sys.argv[1], newline='').read()
t, k = re.subn(r'(if \(old_v0 != VE\[0\]\) begin\s+(?://[^\n]*\s+)?obj_ptr <= 0;)', r'\1 if (sdr_rdy) sdr_wait <= 0;', t)
assert k == 1
open(sys.argv[1], 'w', newline='').write(t)
PY
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows black
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL irem_emu: video_mixer.sv's nets were not found"; exit 1; }
# upstream's controller with its inout reg written as an output and its enable, and the DE25's with upstream's ports
python3 -I - "$O" <<'PY'
import re, subprocess, sys
O = sys.argv[1]
t = open(O + '/up/rtl/sdram.sv').read().replace('\r', '')
def sub(pat, new):
    global t
    t, k = re.subn(pat, new, t, flags=re.S)
    assert k == 1, (pat, k)
sub(r'altddio_out\s*#\(.*?sdramclk_ddr\s*\(.*?\);', 'assign SDRAM_CLK = ~clk;')
sub(r'inout\s+reg \[15:0\] SDRAM_DQ', 'inout [15:0] SDRAM_DQ')
sub(r'assign SDRAM_nCS\b', "reg [15:0] dq10r;\nreg dq10_oe = 0;\nassign SDRAM_DQ = dq10_oe ? dq10r : 16'bz;\nassign SDRAM_nCS")
sub(r"SDRAM_DQ <= 16'bZ;", 'dq10_oe <= 0;')
sub(r'SDRAM_DQ <= saved_data;', 'begin dq10r <= saved_data; dq10_oe <= 1; end')
open(O + '/sdram_own.sv', 'w').write(t)
port = t[t.index('module sdram'):t.index(');', t.index('module sdram')) + 2]
v = subprocess.run(['verilator', '-E', '-P', '-DMISTER_DE25', 'rtl/sdram.sv'], capture_output=True, text=True, check=True).stdout
v = re.sub(r'\bmodule sdram\b', 'module sdram25', v)
open(O + '/sdram_lock.sv', 'w').write(v + port + '\nsdram25 u(.*, .CLK_PIN(irem_emu_tb.emu.pll.outclk_2), .park(1\'b0), .parked());\nendmodule\n')
PY
I=
build() {   # NAME MACROS FILES...
	k=$1; m=$2; shift 2
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE -Wno-TIMESCALEMOD --timescale 1ps/1ps --top-module irem_emu_tb -I. -I"$O" -Isys -Isys/de25 -I"${I}rtl/v30" -I"${I}rtl/nu8051" --Mdir "$O/$k/obj" -o sim \
		-DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $m "$@" tb/de25/irem_emu_chip.sv tb/de25/irem_emu_tb.sv \
		> "$O/$k.build" 2>&1 || { grep -A3 '%Error' "$O/$k.build" | head -30; echo "FAIL irem_emu: $k does not build"; exit 1; }
}
D25="-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1 -DSDR25=emu.sdram"
mkdir -p "$O/rtl"; ln -sfn "$PWD/rtl/v30" "$O/rtl/v30"; mkdir -p "$O/de25" "$O/lock" "$O/own" "$O/fault"; for d in de25 lock own fault; do cp "$O/rom.hex" "$O/$d/"; done
L10=$(echo "$F" | grep -v '^de25/\|^rtl/sdram.sv$' | sed "s|^|$O/up/|")
S10=$(printf '%s ' $S | sed "s|sys/video_mixer.sv|$O/up/video_mixer.sv|")
# shellcheck disable=SC2086
[ "$P" = faults ] || build de25 "$D25" $S $F tb/de25/irem_clk_models.sv
fail=0
one() {   # DIR NAME args...
	d=$1 n=$2; shift 2
	(cd "$O/$d" && ./obj/sim "$@" > "$n.log" 2>&1 || true)
	grep -E '^(CHIP|FAIL|END|PASS|RATE)' "$O/$d/$n.log" | sed "s/^/$d $n: /"
	grep -q '^PASS' "$O/$d/$n.log" || fail=1
}
arms() {   # DIR: every arm that is compared
	for n in $RUNS; do case $n in
	r55) one "$1" r55 +rate=0 +frames=6 +ss ;;
	r50) one "$1" r50 +rate=1 +frames=7 +st=400 ;;
	r57) one "$1" r57 +rate=2 +frames=6 ;;
	r60) one "$1" r60 +rate=3 +frames=7 +st=8 ;;
	esac; done
}
case $P in
lock)
	# shellcheck disable=SC2086
	I="$O/up/"
	build lock "-DSDR25=emu.sdram.u" $S10 $L10 "$O/sdram_lock.sv"
	arms de25 & arms lock; wait
	for n in $RUNS; do
		grep -q '^PASS' "$O/de25/$n.log" && grep -q '^PASS' "$O/lock/$n.log" || fail=1
		for d in de25 lock; do grep -E '^(SIG|PIC|FB|RATE)' "$O/$d/$n.log" | sed 's/a frame .*, //' > "$O/$d/$n.sig" || true; done
		if [ "$(grep -c ^SIG "$O/de25/$n.sig")" -gt 15 ] && cmp -s "$O/de25/$n.sig" "$O/lock/$n.sig"; then echo "ok   $n: alike on every clock, $(grep -c . "$O/de25/$n.sig") lines"
		else echo "FAIL $n: the two texts differ from: $(diff "$O/de25/$n.sig" "$O/lock/$n.sig" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
	done ;;
own)
	# shellcheck disable=SC2086
	I="$O/up/"
	build own "" $S10 $L10 "$O/sdram_own.sv"
	arms de25 & arms own; wait
	for n in $RUNS; do
		grep -q '^PASS' "$O/de25/$n.log" && grep -q '^PASS' "$O/own/$n.log" || fail=1
		for d in de25 own; do grep -E '^(PIC|FB)' "$O/$d/$n.log" | sed -E '/ frame 0:/d; '"$([ $n != r55 ] || echo '/ frame ([89]|[0-9]{2}):/d')" > "$O/$d/$n.pic" || true; done
		if [ "$(grep -c ^PIC "$O/de25/$n.pic")" -gt 3 ] && cmp -s "$O/de25/$n.pic" "$O/own/$n.pic"; then echo "ok   $n: the same pictures, $(grep -c . "$O/own/$n.pic") lines"
		else echo "FAIL $n: other pictures: $(diff "$O/de25/$n.pic" "$O/own/$n.pic" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
	done ;;
rates)
	case $PART in *1*) one de25 turn +rate=0 +frames=2 +st=400 +rl=44 +wg=2 +turn & ;; esac
	case $PART in *2*) one de25 slow +rate=0 +frames=5 +ss +rl=44 +wg=2 ;; esac
	wait
	case $PART in *1*) grep -q '^PASS' "$O/de25/turn.log" && [ "$(grep -c '^RATE' "$O/de25/turn.log")" = 5 ] || fail=1 ;; esac
	case $PART in *2*) grep -q '^PASS' "$O/de25/slow.log" || fail=1 ;; esac ;;
faults)
	fault() {   # NAME FILE SED args...
		n=$1 f=$2 e=$3; shift 3
		sed -E "$e" "$f" > "$O/$n.sv"; cmp -s "$O/$n.sv" "$f" && { echo "FAIL fault $n: the edit matched nothing"; fail=1; return; }
		# shellcheck disable=SC2046,SC2086
		build fault "$D25" $S $(echo "$F" | sed "s|^$f\$|$O/$n.sv|") tb/de25/irem_clk_models.sv
		(cd "$O/fault" && timeout 900 ./obj/sim "$@" +stop > "$n.log" 2>&1 || true)
		if grep -qE '^(CHIP|FAIL)' "$O/fault/$n.log"; then echo "ok   fault $n: $(grep -m1 -E '^(CHIP|FAIL)' "$O/fault/$n.log")"; else echo "FAIL fault $n: not seen"; fail=1; fi
	}
	case $PART in *1*) fault nopark Arcade-IremM72.sv 's/\.park\(sdr_park_s\[1\]\)/.park(1'"'"'b0)/; s/\.parked\(sdr_parked\)/.parked()/; s/^wire CLK_SDRAM, rate_hold, sdr_parked, clk_quiet;/wire CLK_SDRAM, rate_hold, clk_quiet; wire sdr_parked = 1'"'"'b1;/' +rate=0 +frames=2 +turn ;; esac
	case $PART in *2*) fault pitch Arcade-IremM72.sv 's/^assign video_timing = rate_s\[1\] \? VIDEO_60HZ/assign video_timing = rate_s[1] ? VIDEO_57HZ/' +rate=0 +frames=2 +turn ;; esac
	case $PART in *3*) fault wrongpll de25/rtl/pll.sv 's/else s60 <= go\[1\];/else s60 <= ~go[1];/' +rate=0 +frames=2 +turn ;; esac
	case $PART in *4*) fault stuck rtl/m72.v 's/^wire \[8:0\] resume_v = .*/wire [8:0] resume_v = paused_v;/' +rate=1 +frames=2 +turn
		fault linehang rtl/sprite.sv 's/if \(sdr_rdy\) sdr_wait <= 0;/if (1'"'"'b0) sdr_wait <= 0;/' +rate=2 +frames=6 ;; esac
	;;
esac
[ $fail = 0 ] && echo "irem_emu $P: PASS" || { echo "irem_emu $P: FAIL"; exit 1; }
