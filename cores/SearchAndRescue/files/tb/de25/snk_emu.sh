#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (snk_emu_tb.sv): the core's top file and everything under it, with the DE25 build's macros and as the DE10
# text (snk_ref.py), on a made-up image; the machine must run the same, clock for clock. Planted faults must show.
# The comparison sends the first 16 KB of the image and finds the rest in its place; --full sends all of it to the DE25 build.
# usage: tb/de25/snk_emu.sh [--full | --faults]   needs verilator and ghdl   env: DE25_TB_OUT (default tb/out/de25), SNK_FRAMES (default 10)
# --faults: the planted faults alone, after a run without arguments (each takes a build)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/snk_emu; mkdir -p "$O"; O=$(cd "$O" && pwd)
QSF=$(ls ./*_DE25.qsf)
TOP=$(sed -n 's/^set_global_assignment -name SYSTEMVERILOG_FILE.* \.\.\/\([A-Za-z0-9]*\.sv\) \]$/\1/p' de25/files_de25.qip)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]*\)".*/\1/p' "$QSF"); [ -n "$GAP" ] || { echo "FAIL snk_emu: no MISTER_OCRAM_FIO_GAP"; exit 1; }
PH=$(sed -n 's/^72\.0* 72\.0*@\([0-9]*\)ps 72\.0*@[0-9]*ps$/\1/p' de25/core_mhz); CP=$(sed -n 's/^72\.0* 72\.0*@[0-9]*ps 72\.0*@\([0-9]*\)ps$/\1/p' de25/core_mhz)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
sh tb/de25/snk_t80.sh "$O/t80.v" || { echo "FAIL snk_emu: the CPU's netlist"; exit 1; }
# the DE10's SDRAM controller as a netlist
mkdir -p "$O/w"; tr -d '\r' < rtl/mem/sdram.vhd | sed 's/CLK_FREQ : real;/CLK_FREQ : real := 72.0;/' > "$O/w/sdram.vhd"; tr -d '\r' < rtl/mem/math.vhd > "$O/w/math.vhd"
ghdl -a --std=08 -frelaxed --workdir="$O/w" "$O/w/math.vhd" "$O/w/sdram.vhd"
ghdl --synth --std=08 -frelaxed --workdir="$O/w" --out=verilog sdram 2> "$O/w/err" | sed 's/^module sdram$/module sdram #(parameter real CLK_FREQ = 72.0)/' > "$O/sdram10.v"
grep -q '^module sdram #' "$O/sdram10.v" || { echo "FAIL snk_emu: no netlist of the DE10's controller"; exit 1; }
if grep -q 'write_pad_oe' "$O/sdram10.v"; then OE10="emu.sdram.write_pad_oe[0]"; else OE10="emu.sdram.dq_oe"; fi
S="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv
	sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/arcade_video.v"
FX=$(sed -n 's/.*qip_path) \.\.\/\(\S*fx68k\.sv\) \]/\1/p' de25/files_de25.qip); cp "$(dirname "$FX")"/*.mem "$O/"
# this fx68k assigns the members of an unpacked struct in two ways, which Verilator refuses; its later release has the struct packed
sed 's/^typedef struct {/typedef struct packed {/' "$FX" > "$O/fx68k.sv"
R=$(sed -n 's/.*qip_path) \.\.\/\(rtl\/\S*\.s*v\) \]/\1/p' de25/files_de25.qip | grep -v 'fx68k\.sv')
D=$(sed -n 's/.*qip_path) \(rtl\/\S*\.s*v\) \]/de25\/\1/p' de25/files_de25.qip)
RAM=$(echo "$D" | grep 'snk_rom_a5')
# the FM chip of a core whose DE25 list has another form of it, and the reset the DE10 text alone uses
J10=; echo "$D" | grep -q jtopl_ce && J10=$(git ls-files 'rtl/jtopl/hdl/*.v')
[ ! -f rtl/controls/snk68_reset.sv ] || echo "$R" | grep -q snk68_reset || J10="$J10 rtl/controls/snk68_reset.sv"
python3 -B -I tb/de25/snk_ref.py "$TOP" "$O/top10.sv" > "$O/ref.log" || { cat "$O/ref.log"; echo "FAIL snk_emu: snk_ref.py"; exit 1; }
# sys/video_mixer.sv's DE10 text declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and shows
# black. The DE10 build takes a copy with the three nets declared outside, as upstream's own copy of the file had them.
sed -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' sys/video_mixer.sv > "$O/video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/video_mixer.sv")" = 6 ] || { echo "FAIL snk_emu: video_mixer.sv's nets were not found"; exit 1; }
# the DE10's own phases (its PLL's -4513 ps, and the capture clock of the cores that have one)
PH10=9376 CP10=5555
build() {   # NAME MACROS FILES...
	b=$1 m=$2; shift 2; rm -rf "${O:?}/$b"
	# shellcheck disable=SC2086
	verilator --binary --timing --no-assert -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -CFLAGS "-O2" --timescale 1ps/1ps --top-module snk_emu_tb -I"$O" -Itb/de25 -Isys -Isys/de25 -Irtl/fx68k -Irtl/fx86k -I. \
		--Mdir "$O/$b" -o sim -DGAP="$GAP" -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1 -DMISTER_FB=1 -DPAUSE_OUTPUT_DIM=1 $m \
		tb/de25/snk_sdram_model.sv tb/de25/snk_emu_tb.sv "$O/fx68k.sv" "$O/t80.v" "$@" > "$O/$b.build" 2>&1 ||
		{ grep -A3 '%Error' "$O/$b.build" | head -40; echo "FAIL snk_emu: $b does not build"; exit 1; }
}
M25="-DPHASE=$PH -DCAPT=$CP -DLOCK=400 -DCTL_OE=emu.sdram.dq_oe[0] -DMISTER_DE25=1 -DMISTER_LW_PAD=1 -DMISTER_OCRAM_OSD=1"
if [ "${1:-}" != --faults ]; then
# shellcheck disable=SC2086
build de25 "$M25" $S $R $D "$TOP" sys/de25/de25_sdram_clk.sv
if [ "${1:-}" = --full ]; then cd "$O"; de25/sim +all +frames=7 > full.log 2>&1 || true; grep -E '^(LOAD|FAIL|CHIP|END|PASS)' full.log; grep -q '^PASS' full.log; exit; fi
# shellcheck disable=SC2046,SC2086
build de10 "-DPHASE=$PH10 -DCAPT=$CP10 -DLOCK=440 -DCTL_OE=$OE10" $(echo $S | sed "s|sys/video_mixer.sv|$O/video_mixer.sv|") $R $RAM $J10 "$O/sdram10.v" tb/de25/snk_dpram.v "$O/top10.sv"
fail=0 T=$PWD
cd "$O"      # the CPU's microcode files are read from here
F=${SNK_FRAMES:-10}
for p in 0 1 2; do
	de25/sim +run=$p +frames="$F" > "de25_$p.log" 2>&1 & q=$!
	de10/sim +run=$p +frames="$F" > "de10_$p.log" 2>&1 || true
	wait $q || true
	for b in de25 de10; do
		grep -E '^(FAIL|CHIP|END|PASS)' "${b}_$p.log" | sed "s/^/$b: /"; grep '^PIC' "${b}_$p.log" | tail -1 | sed "s/^/$b: /"
		grep -q '^PASS' "${b}_$p.log" || fail=1
	done
	grep '^SIG' "de25_$p.log" > a || true; grep '^SIG' "de10_$p.log" > b || true
	if [ "$(grep -c . a)" -gt 20 ] && cmp -s a b; then echo "ok   run $p: DE25 and DE10 text alike at all $(grep -c . a) signatures, the last at clock $(tail -n 1 a | cut -d' ' -f2)"
	else echo "FAIL run $p: the two texts run differently from: $(diff a b | head -3 | tr '\n' ' ')"; fail=1; fi
done
de25/sim +run=0 +bad=512 +frames=2 > bad.log 2>&1 || true
grep '^SIG' bad.log > c || true; grep '^SIG' de10_0.log | head -n "$(grep -c . c)" > d || true
if [ -s c ] && ! cmp -s c d; then echo "ok   control: one wrong word of the program changes the signature"; else echo "FAIL control: a wrong word was not seen"; fail=1; fi
[ $fail = 0 ] && echo "snk_emu: PASS" || { echo "snk_emu: FAIL"; exit 1; }
exit; fi
fail=0
[ -s "$O/de10_1.log" ] || { echo "FAIL snk_emu --faults: run it without arguments first"; exit 1; }
while IFS='|' read -r n f e; do
	[ "$f" != TOP ] || f=$TOP
	sed -E "$e" "$f" > "$O/fault.v"; cmp -s "$f" "$O/fault.v" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	mv "$O/fault.v" "$O/fault.sv"
	# shellcheck disable=SC2046,SC2086
	build fault "$M25" $S $(echo $R $D "$TOP" | sed "s#\(^\| \)$f\( \|\$\)#\1$O/fault.sv\2#") sys/de25/de25_sdram_clk.sv
	grep -q '"[^"]*/fault.sv"' "$O"/fault/*verFiles.dat || { echo "FAIL fault $n: not in the build"; fail=1; continue; }
	# "run 0, ...": a fault that shows only when the program is past its start: seven frames without pauses
	case $n in "run 0, "*) p=0 g=7;; *) p=1 g=2;; esac
	(cd "$O"; fault/sim +run=$p +frames=$g > fault.log 2>&1 || true; grep '^SIG' fault.log > c || true; grep '^SIG' "de10_$p.log" | head -n "$(grep -c . c)" > d || true)
	if [ -s "$O/c" ] && ! cmp -s "$O/c" "$O/d"; then echo "ok   fault $n: differs from signature $(cmp "$O/c" "$O/d" | sed 's/.*line //') on"; else echo "FAIL fault $n was not seen"; fail=1; fi
done < tb/de25/snk_emu_faults.txt
[ $fail = 0 ] && echo "snk_emu --faults: PASS" || { echo "snk_emu --faults: FAIL"; exit 1; }
