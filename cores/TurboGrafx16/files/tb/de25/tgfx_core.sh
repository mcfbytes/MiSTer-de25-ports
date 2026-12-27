#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs the whole core, emu as the DE25 build reads it (the VHDL as GHDL's netlist), with a test program on its CPU, a
# strict SDRAM chip and a bench host (tgfx_core_tb.sv, tgfx_prog.py). usage: tb/de25/tgfx_core.sh [MS [GAP ...]]
#   MS   simulated milliseconds (default 150)   GAP  clk_sys between file words (default 7, the mailbox's, and 5)
# Then two runs of the status word's order (GAP 7): sent while the CPU still reads the sector, which must pass, and sent
# before the sector, which the core cannot take (SCSI.vhd, SP_FREE): test 9 must fail there.
# needs Verilator, GHDL; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
MS=${1:-150}; [ $# -gt 0 ] && shift
[ $# -gt 0 ] || set -- 7 5
O=${DE25_TB_OUT:-tb/out/de25}/tgfx_core
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/tgfx_vhdl.sh "$O"
python3 -I tb/de25/tgfx_prog.py "$O/rom.hex"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)"$/-D\1/p' TurboGrafx16_DE25.qsf | tr '\n' ' ')
# shellcheck disable=SC2086
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-TIMESCALEMOD --x-assign 0 \
	$D -I"$O" -I. -Isys --Mdir "$O/vl" --top-module tgfx_core_tb -o core ${VLJ:--j 1} \
	tb/de25/tgfx_core_tb.sv tb/de25/tgfx_sdram_model.sv tb/de25/tgfx_stubs.sv sys/de25/de25_sdram_clk.sv de25/rtl/pll.sv \
	de25/rtl/tgfx_ram_a5.sv de25/rtl/tgfx_fifo_a5.sv "$O/pce_top.v" "$O/palette.v" sys/video_freak.sv sys/video_mixer.sv \
	sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/iir_filter.v rtl/hps_ext.v rtl/sdram.v \
	rtl/color_mix.sv rtl/cheatcodes.sv rtl/arcade.sv rtl/mb128.sv rtl/xe1ap.v TurboGrafx16.sv > "$O/build.log" 2>&1 ||
	{ grep -m20 'Error\|error' "$O/build.log"; echo "tgfx_core: FAIL (build)"; exit 1; }
fail=0
for g in "$@"; do
	(cd "$O" && ./vl/core +ms="$MS" +gap="$g") > "$O/run_$g.log" 2>&1 || true
	echo "== gap $g, $MS ms"; grep -v '^- ' "$O/run_$g.log" || true
	grep -q '^PASS tgfx_core' "$O/run_$g.log" && ! grep -q '^FAIL\|FAILED' "$O/run_$g.log" || fail=1
done
for e in 1 2; do
	(cd "$O" && ./vl/core +ms="$MS" +gap=7 +early=$e) > "$O/run_early$e.log" 2>&1 || true
	echo "== status $([ $e = 1 ] && echo during || echo before) the sector, $MS ms"; grep -v '^- ' "$O/run_early$e.log" || true
	if [ $e = 1 ]; then grep -q '^PASS tgfx_core' "$O/run_early1.log" && ! grep -q '^FAIL\|FAILED' "$O/run_early1.log" || fail=1
	else grep -q '^test  *9: FAILED' "$O/run_early2.log" && echo "ok   the wrong order fails test 9, as it should" || fail=1; fi
done
[ $fail = 0 ] && echo "tgfx_core: PASS" || { echo "tgfx_core: FAIL"; exit 1; }
