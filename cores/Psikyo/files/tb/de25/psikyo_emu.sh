#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core beside the DE10's text (psikyo_emu_tb.sv): both CPUs' buses, the picture, the sound and the turned picture in the DDR
# must agree signature for signature, on the three boards and with both ways to load; then planted faults must show.
# The DE10 side: upstream's files (git show BASE), the SDRAM controller with this board's start-up length and refresh interval, so that
# both refresh in one clock. In both the DDR loader's length is 0x8000 bytes, not 18.5 MB.
# usage: tb/de25/psikyo_emu.sh [runs|sh201b|ka302c|hq2x|sh404|crt|faults]   (runs: the five; one alone takes about 8 minutes)   needs GHDL, Verilator 5, python3, git; env: DE25_TB_OUT, PS_FRAMES (default 6), BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/psikyo_emu; mkdir -p "$O"; O=$(cd "$O" && pwd); BASE=${BASE:-master}
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' Psikyo_DE25.qsf)
sh tb/de25/psikyo_vhdl.sh "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
F=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\]$/de25\/\2/p' de25/files_de25.qip | sed 's|^de25/\.\./||' | grep -v '^sys/')
rm -rf "$O/up"; mkdir -p "$O/up"
git archive "$BASE" rtl Psikyo.sv | tar -x -C "$O/up"
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows black
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL psikyo_emu: video_mixer.sv's nets were not found"; exit 1; }
C=rtl/memory/sdram/sdram.sv
sed -i -E 's/rfs_cnt == 670/rfs_cnt == 655/; s/reg \[4:0\] reset=5.h1f;/reg [10:0] reset = 11'"'"'d1812;/; s/reset <= 5.h1f;/reset <= 11'"'"'d1812;/; s/reg \[1:0\] mode;/reg [1:0] mode = MODE_RESET;/' "$O/up/$C"
[ "$(git show "$BASE:$C" | diff - "$O/up/$C" | grep -c '^>')" = 4 ] || { echo "FAIL psikyo_emu: the DE10's controller"; exit 1; }
sed 's/LENGTH = 28.h1280000/LENGTH = 28'"'"'h8000/' rtl/memory/rom_loader.sv > "$O/rom_loader.sv"
grep -q "28'h8000" "$O/rom_loader.sv" || { echo "FAIL psikyo_emu: the loader's length"; exit 1; }
build() {   # NAME MACROS FILES...
	k=$1; m=$2; shift 2
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR_DE10 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE -Wno-TIMESCALEMOD --timescale 1ps/1ps --top-module psikyo_emu_tb -I. -I"$O" -Isys -Isys/de25 --Mdir "$O/$k/obj" -o sim \
		-DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $m "$@" "$O/tg68.v" "$O/t80.v" tb/de25/psikyo_sdram_model.sv tb/de25/psikyo_emu_tb.sv \
		> "$O/$k.build" 2>&1 || { grep -A3 '%Error' "$O/$k.build" | head -30; echo "FAIL psikyo_emu: $k does not build"; exit 1; }
}
D25="-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1"
L25=$(echo "$F" | sed "s|^rtl/memory/rom_loader.sv\$|$O/rom_loader.sv|")
mkdir -p "$O/de25" "$O/de10" "$O/fault"
# shellcheck disable=SC2086
build de25 "$D25" $S sys/de25/de25_sdram_clk.sv $L25
L10=$(echo "$F" | grep -v '^de25/' | sed "s|^|$O/up/|; s|^$O/up/rtl/memory/rom_loader.sv\$|$O/rom_loader.sv|")
# shellcheck disable=SC2046,SC2086
build de10 "-I$O/up/rtl/sound/jt10/hdl" $(printf '%s ' $S | sed "s|sys/video_mixer.sv|$O/up/video_mixer.sv|") $L10 "$O/up/rtl/video/screen_rotate_two.sv"
fail=0 N=${PS_FRAMES:-6}
sims() { mkdir -p "$O/$1/rtl/sound"; ln -sfn "$PWD/rtl/sound/opl4" "$O/$1/rtl/sound/opl4"; cp "$O/rom.hex" "$O/z80.hex" "$O/$1/"; }
run() {   # NAME MOD args...
	n=$1 mod=$2; shift 2
	python3 -B -I tb/de25/psikyo_prog.py "$O" "$mod"; sims de25; sims de10; sims fault
	(cd "$O/de25" && ./obj/sim +mod="$mod" "$@" > "$n.log" 2>&1 || true) & q=$!
	(cd "$O/de10" && ./obj/sim +mod="$mod" "$@" > "$n.log" 2>&1 || true)
	wait $q || true
	for b in de25 de10; do
		grep -E '^(CHIP|FAIL|END|SAVE|PASS|BENCH)' "$O/$b/$n.log" | sed "s/^/$b: /"
		grep -q '^PASS' "$O/$b/$n.log" || fail=1
		grep -E '^(SIG|SAVE|PIC|FB)' "$O/$b/$n.log" > "$O/$b/$n.sig" || true
	done
	if [ "$(grep -c ^SIG "$O/de25/$n.sig")" -gt 20 ] && cmp -s "$O/de25/$n.sig" "$O/de10/$n.sig"; then echo "ok   run $n: DE25 and DE10 text alike at all $(grep -c . "$O/de25/$n.sig") lines"
	else echo "FAIL run $n: the two texts run differently from: $(diff "$O/de25/$n.sig" "$O/de10/$n.sig" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
}
# status bits: 48:47 turned, 49 upside down, 46:44 effect (1: HQ2x), 64 CRT adjust, 79:80 stereo
P=${1:-runs}
[ "$P" = build ] && exit 0
want() { [ "$P" = runs ] || [ "$P" = "$1" ]; }
if [ "$P" != faults ]; then
if want sh201b; then run sh201b   02 +frames="$N" +st=800000000000; fi
if want ka302c; then run ka302c   01 +frames="$N" +st=1000000000000 +bytes; fi
if want hq2x; then run hq2x     01 +frames=4 +st=1100000000000; fi
if want sh404; then run sh404    0d +frames="$N" +st=2000000000000; fi
if want crt; then run crt      02 +frames="$N" +st=42a0000000000000000; fi
else
run sh201b   02 +frames="$N" +st=800000000000
# this board's DDR: a read answers late, a write keeps the port: the same machine from its release on
python3 -B -I tb/de25/psikyo_prog.py "$O" 02; sims de25; sims fault
(cd "$O/de25" && ./obj/sim +mod=02 +frames=2 +st=800000000000 +rl=60 +wg=3 > slow.log 2>&1 || true)
grep -q "the SDRAM\|loader's\|player\|outside" "$O/de25/slow.log" && { echo "FAIL the slow DDR"; fail=1; }
(cd "$O/de25" && ./obj/sim +mod=02 +frames=2 +bad=4110 > bad.log 2>&1 || true)
grep '^SIG' "$O/de25/bad.log" > "$O/c" || true; grep '^SIG' "$O/de25/sh201b.sig" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
if [ -s "$O/c" ] && ! cut -d' ' -f1-3 "$O/c" | cmp -s - "$(cut -d' ' -f1-3 "$O/d" > "$O/e"; echo "$O/e")"; then echo "ok   control: one wrong byte of the program's data changes the signature"; else echo "FAIL control: a wrong byte was not seen"; fail=1; fi
fault() {   # NAME FILE SED RUN-LOG args...
	n=$1 f=$2 e=$3 ref=$4; shift 4
	sed -E "$e" "$f" > "$O/$n.sv"; cmp -s "$O/$n.sv" "$f" && { echo "FAIL control $n: the edit matched nothing"; fail=1; return; }
	# shellcheck disable=SC2046,SC2086
	build fault "$D25" $S sys/de25/de25_sdram_clk.sv $(echo "$L25" | sed "s|^$f\$|$O/$n.sv|")
	(cd "$O/fault" && ./obj/sim "$@" > "$n.log" 2>&1 || true)
	grep -E '^(SIG|PIC|FB)' "$O/fault/$n.log" > "$O/c" || true; grep -E '^(SIG|PIC|FB)' "$O/de25/$ref.sig" | head -n "$(grep -c . "$O/c")" > "$O/d" || true
	if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   control $n: seen"; else echo "FAIL control $n: not seen"; fail=1; fi
}
fault lastword rtl/memory/sdram/sdram.sv 's/if \(last_word\) dout_r\[63:48\] <= dq_in;/if (last_word) dout_r[63:48] <= dout_r[47:32];/' sh201b +mod=02 +frames=2 +st=800000000000
fault highbyte rtl/memory/dpram.sv 's/(bh\[a_addr\] <= a_wdata)\[DATA_WIDTH-1:8\]/\1[7:0]/' sh201b +mod=02 +frames=2 +st=800000000000
fault onedot de25/rtl/psikyo_rotate_a5.sv 's/p_wr   <= ~keep;/p_wr   <= ~keep \& (x != 11'"'"'d9);/' sh201b +mod=02 +frames=6 +st=800000000000
fault fmmute rtl/sound/jt10/hdl/jt12_top.v "s/\.op_result  \( op_result_hd  \)/.op_result  ( 14'd0 )/" sh201b +mod=02 +frames=2 +st=800000000000
fi
[ $fail = 0 ] && echo "psikyo_emu $P: PASS" || { echo "psikyo_emu: FAIL"; exit 1; }
