#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core beside the DE10's text (nmk16_emu_tb.sv), a made-up board of each of the four projects (nmk16_prog.py): the 68000's bus, the
# four SDRAM ports, the picture, the sound, the savestate and the turned picture in the DDR must agree on every clock; then planted faults.
# The DE10 side is upstream's text (git archive BASE) without a change, with stand-ins for its PLLs and its altddio_out.
# usage: tb/de25/nmk16_emu.sh [afega|gunnail|macross2|raphero|faults]   needs Verilator 5, python3, git; env: DE25_TB_OUT, NMK_FRAMES (default 5), BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
P=${1:-afega}; N=${NMK_FRAMES:-5}; BASE=${BASE:-master}
case $P in
	afega|faults) FAM=0 T=Afega Q=de25/files_de25.qip R=NMK16_DE25 ;;
	gunnail)  FAM=1 T=Gunnail Q=de25/files_de25_gunnail.qip R=NMK16_Gunnail_DE25 ;;
	macross2) FAM=2 T=Macross2 Q=de25/files_de25_macross2.qip R=NMK16_Macross2_DE25 ;;
	raphero)  FAM=3 T=Raphero Q=de25/files_de25_raphero.qip R=NMK16_Raphero_DE25 ;;
	*) echo "usage: $0 [afega|gunnail|macross2|raphero|faults]"; exit 2 ;;
esac
O=${DE25_TB_OUT:-tb/out/de25}/nmk16_emu_$P; mkdir -p "$O"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' $R.qsf)
python3 -B -I tb/de25/nmk16_prog.py "$O" "$(echo $T | tr A-Z a-z)"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v sys/video_freak.sv"
F=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\]$/de25\/\2/p' $Q | sed 's|^de25/\.\./||' | grep -v '^sys/')
rm -rf "$O/up"; mkdir -p "$O/up"
git archive "$BASE" rtl NMK16_$T.sv | tar -x -C "$O/up"
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows black
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/up/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/video_mixer.sv")" = 6 ] || { echo "FAIL nmk16_emu: video_mixer.sv's nets were not found"; exit 1; }
build() {   # NAME MACROS INCLUDES-AT FILES...
	k=$1; m=$2; M=; [ $FAM != 1 ] || M=-I${3}rtl/m68705; shift 3
	mkdir -p "$O/$k/rtl"
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE -Wno-TIMESCALEMOD -Wno-ASCRANGE --timescale 1ps/1ps --top-module nmk16_emu_tb -I. -I"$O" -Isys -Isys/de25 $M --Mdir "$O/$k/obj" -o sim \
		-DGAP="$GAP" -DFAM=$FAM -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 $m "$@" tb/de25/nmk16_clk_models.sv tb/de25/nmk16_emu_chip.sv tb/de25/nmk16_emu_tb.sv \
		> "$O/$k.build" 2>&1 || { grep -A3 '%Error' "$O/$k.build" | head -30; echo "FAIL nmk16_emu: $k does not build"; exit 1; }
	# the memory files that the text names without a folder, or from the project's folder
	ln -sfn "$PWD/rtl/tdragon2" "$O/$k/rtl/tdragon2"
	cp rtl/third_party/fx68k/microrom.mem rtl/third_party/fx68k/nanorom.mem rtl/m68705/6805.uc "$O"/*.hex "$O/$k/"
	find rtl/third_party -name '*.hex' -exec cp {} "$O/$k/" \;
}
D25="-DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1"
# shellcheck disable=SC2086
build de25 "$D25" "" $S sys/de25/de25_sdram_clk.sv $F
fail=0
if [ "$P" != faults ]; then
L10=$(echo "$F" | grep -v '^de25/' | sed "s|^|$O/up/|")
# shellcheck disable=SC2046,SC2086
build de10 "" "$O/up/" $(printf '%s ' $S | sed "s|sys/video_mixer.sv|$O/up/video_mixer.sv|") $L10
fi
run() {   # NAME args...
	n=$1; shift
	(cd "$O/de25" && ./obj/sim "$@" > "$n.log" 2>&1 || true) & q=$!
	(cd "$O/de10" && ./obj/sim "$@" > "$n.log" 2>&1 || true)
	wait $q || true
	for b in de25 de10; do
		grep -E '^(CHIP|FAIL|END|PASS)' "$O/$b/$n.log" | sed "s/^/$b $n: /"
		grep -q '^PASS' "$O/$b/$n.log" || fail=1
		grep -E '^(SIG|PIC|FB)' "$O/$b/$n.log" > "$O/$b/$n.sig" || true
	done
	if [ "$(grep -c ^SIG "$O/de25/$n.sig")" -gt 15 ] && cmp -s "$O/de25/$n.sig" "$O/de10/$n.sig"; then echo "ok   $n: DE25 and DE10 text alike on every clock, $(grep -c . "$O/de25/$n.sig") lines"
	else echo "FAIL $n: the two texts differ from: $(diff "$O/de25/$n.sig" "$O/de10/$n.sig" | head -3 | tr '\n' ' ' | cut -c1-200)"; fail=1; fi
}
if [ "$P" != faults ]; then
	run straight +frames="$N"
	run turned   +frames="$((N + 1))" +st=100 +ss
	exit $fail
fi
# this board's DDR: 460 ns to a read's answer and a write that keeps the port: the same machine from its release on
(cd "$O/de25" && ./obj/sim +frames=5 +st=100 +ss +rl=44 +wg=2 > slow.log 2>&1 || true)
grep -E '^(CHIP|FAIL|END|PASS)' "$O/de25/slow.log" | sed 's/^/slow DDR: /'; grep -q '^PASS' "$O/de25/slow.log" || fail=1
fault() {   # NAME FILE SED args...
	n=$1 f=$2 e=$3; shift 3
	sed -E "$e" "$f" > "$O/$n.sv"; cmp -s "$O/$n.sv" "$f" && { echo "FAIL fault $n: the edit matched nothing"; fail=1; return; }
	# shellcheck disable=SC2046,SC2086
	build fault "$D25" "" $S sys/de25/de25_sdram_clk.sv $(echo "$F" | sed "s|^$f\$|$O/$n.sv|")
	(cd "$O/fault" && timeout 400 ./obj/sim "$@" > "$n.log" 2>&1 || true)
	if grep -qE '^(CHIP|FAIL)' "$O/fault/$n.log"; then echo "ok   fault $n: $(grep -m1 -E '^(CHIP|FAIL)' "$O/fault/$n.log")"; else echo "FAIL fault $n: not seen"; fail=1; fi
}
# the control: what the faults are run with must pass without one
(cd "$O/de25" && ./obj/sim +frames=5 > control.log 2>&1 || true)
grep -q '^PASS' "$O/de25/control.log" && echo "ok   control: passes without a fault" || { echo "FAIL control: does not pass without a fault"; fail=1; }
fault oddcol rtl/sdram.sv "s/2'b00, a\[9:2\], 1'b1/2'b00, a[9:2], 1'b0/" +frames=5
fault window rtl/gunnail/gunnail_core.sv 's/we_lo & \(port_addr\[14:11\] == cfg_sprdma_word\[14:11\]\)/we_lo \& (port_addr[14:11] == 4'"'"'h9)/' +frames=5
fault length rtl/ddr_rom_load.sv 's/len <= h_addr;/len <= h_addr - 27'"'"'d8;/' +frames=5
fault refclk NMK16_Afega.sv 's/\.refclk\(PLL_REFCLK\)/.refclk(CLK_50M)/' +frames=5
fault nogate de25/rtl/pll_video96.sv 's/\.ena\(rel\[1\]\)/.ena(1'"'"'b1)/' +frames=5
[ $fail = 0 ] && echo "nmk16_emu $P: PASS" || { echo "nmk16_emu $P: FAIL"; exit 1; }
