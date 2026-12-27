#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches the core's two FIFOs (gnw_fifo_tb.sv), once with the crossing model of sys/lw_cdc.sv for each of four seeds.
# usage: tb/de25/gnw_fifo.sh [ALTERA_MF_V]   (needs iverilog; altera_mf.v is Intel's simulation library, not in this
#        repository: with it, the line FIFO also runs beside the DE10's dcfifo_mixed_widths)
# env:   GNW_SEEDS (default "0 1 2 3 4")   DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gnw_fifo; mkdir -p "$O"
set -- ${1:+"$1"}
mf=""; if [ $# = 1 ]; then
	sed 's/^module image_fifo\b/module image_fifo_de10/' rtl/ip/image_fifo.v > "$O/image_fifo_de10.v"; mf="-DGNW_MF $O/image_fifo_de10.v $1"
fi
fails=0
for s in ${GNW_SEEDS:-0 1 2 3 4}; do
	x="-DLW_TB_CDC"; [ $s = 0 ] && x=""      # seed 0: without the crossing model
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_LW=1 $x -s gnw_fifo_tb -o "$O/tb$s.vvp" tb/de25/gnw_fifo_tb.sv tb/de25/gnw_ram_model.sv \
		de25/rtl/ram_a5.sv sys/lw_cdc.sv de25/rtl/video_packet_fifo.sv de25/rtl/image_fifo.sv $mf > "$O/$s.log" 2>&1 &&
		vvp -n "$O/tb$s.vvp" +lw_seed=$s >> "$O/$s.log" 2>&1 || true
	grep '^FAIL\|FIFO' "$O/$s.log" | head -6 | sed "s/^/seed $s: /"
	grep -q '^PASS' "$O/$s.log" || { echo "FAIL gnw_fifo seed $s"; tail -3 "$O/$s.log"; fails=1; }
done
[ $fails = 0 ] && echo "PASSED gnw_fifo" || { echo "FAILED gnw_fifo"; exit 1; }
