#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The framework's mailbox bench (tb/ocram_tb.sv) at this core's clk_sys, 14.318 MHz, with its OSD and download lane and its
# GAP: slower than the framework's own runs. Two forms, three seeds each, side by side; every run must print PASSED.
# usage: tb/de25/iigs_ocram.sh   needs Icarus Verilog 12   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/iigs_ocram; mkdir -p "$O"; fail=0
G=$(sed -n 's/.*MISTER_OCRAM_FIO_GAP=\([0-9]*\).*/\1/p' Apple-IIgs_DE25.qsf)
for m in plain cdc; do
	d=; [ $m = cdc ] && d=-DLW_TB_CDC
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 -DMISTER_LW -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DMISTER_OCRAM_FIO -DMISTER_OCRAM_FIO_GAP="$G" -DMISTER_OCRAM_POLL=10 \
		-DOCRAM_TB_SYS_HP_PS=34921 $d -I sys -s ocram_tb -o "$O/$m.vvp" tb/ocram_tb.sv sys/hps_ocram_master.sv sys/ocram_axi.sv \
		sys/ocram_arb.sv sys/ocram_evt_wr.sv sys/hps_ocram_rx.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_mnt_wr.sv \
		sys/ocram_osd_wr.sv sys/ocram_blk_req.sv sys/lw_cdc.sv sys/osd.v sys/lw_lane.sv sys/hps_io.sv
	for s in 1 2 3; do vvp -n "$O/$m.vvp" +lw_seed=$s > "$O/$m$s.log" 2>&1 & done
done
wait
for r in plain1 plain2 plain3 cdc1 cdc2 cdc3; do
	if grep -q '^PASSED' "$O/$r.log" && ! grep -q '^FAILED' "$O/$r.log"; then echo "ok   $r: $(grep -m1 '^PASSED' "$O/$r.log")"
	else echo "FAIL $r: $(grep '^FAILED\|FAIL\|LANE' "$O/$r.log" | head -5 | tr '\n' ' ')"; tail -5 "$O/$r.log"; fail=1; fi
done
if [ $fail = 0 ]; then echo "PASSED: iigs_ocram, gap $G"; else echo "FAILED: iigs_ocram"; exit 1; fi
