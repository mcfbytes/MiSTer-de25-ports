#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The framework's mailbox bench (tb/ocram_tb.sv) with clk_sys at this core's 11 MHz and its macros: the OSD tier, plain
# and with the crossing cells' delay models. The bench's limits are for faster clocks; a copy here gets 800 ms.
# usage: tb/de25/av_ocram11.sh   env: OCRAM11_SEEDS (default "1 2 3"), DE25_TB_OUT, DE25_TB_IMAGE (an image with Icarus 12)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/ocram11; mkdir -p "$O"; O=$(cd "$O" && pwd)
if [ -n "${DE25_TB_IMAGE:-}" ]; then
	R="docker run --rm --cpus 1 --memory 6g -u $(id -u):$(id -g) -v $PWD:$PWD:ro -v $O:$O -w $PWD $DE25_TB_IMAGE"
else R=; fi
sed 's/^initial begin #[0-9]* \$display("FAILED: timeout")/initial begin #800000000 $display("FAILED: timeout")/' tb/ocram_tb.sv > "$O/ocram_tb.sv"
! cmp -s tb/ocram_tb.sv "$O/ocram_tb.sv" || { echo "FAIL av_ocram11: the bench's limit line has changed"; exit 1; }
fail=0
for m in plain cdc; do
	d=; [ $m = plain ] || d=-DLW_TB_CDC
	# shellcheck disable=SC2086
	$R iverilog -g2012 -DMISTER_DE25 -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DMISTER_OCRAM_POLL=10 -DOCRAM_TB_SYS_HP_PS=45455 $d -I sys -I tb \
		-s ocram_tb -o "$O/$m.vvp" "$O/ocram_tb.sv" sys/hps_ocram_master.sv sys/ocram_axi.sv sys/ocram_arb.sv sys/ocram_evt_wr.sv \
		sys/hps_ocram_rx.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_mnt_wr.sv sys/ocram_osd_wr.sv \
		sys/ocram_blk_req.sv sys/lw_cdc.sv sys/osd.v > "$O/$m.build" 2>&1 || { echo "FAIL av_ocram11: $m does not build"; head -20 "$O/$m.build"; exit 1; }
	for s in ${OCRAM11_SEEDS:-1 2 3}; do
		$R vvp -n "$O/$m.vvp" "+lw_seed=$s" > "$O/$m.$s.log" 2>&1 || true
		echo "$m seed $s: $(grep -E '^(PASSED|FAILED|FAIL)' "$O/$m.$s.log" | head -3)"
		grep -q '^PASSED' "$O/$m.$s.log" && ! grep -q '^FAIL' "$O/$m.$s.log" || { tail -3 "$O/$m.$s.log"; fail=1; }
	done
done
[ $fail = 0 ] && echo "av_ocram11: PASS" || { echo "av_ocram11: FAIL"; exit 1; }
