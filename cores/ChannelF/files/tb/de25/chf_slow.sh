#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The framework's host link benches at this core's clk_sys, 3.579545 MHz (half period 139682 ps): de25/NOTES.md, "Checks".
#   osd fio   tb/ocram_tb.sv, the mailbox with the OSD; with the OSD and the download, as in the DE25 build
#   dl        tb/fio_tb.sv, the download player against its golden model
#   pad       tb/lw_tb.sv, the window with the pads and events
#   all       the same with every tier, most of them not built here: over two hours a seed, not in the default list
# usage: tb/de25/chf_slow.sh [bench[_plain|_cdc] ...]   (default: osd fio dl pad; _cdc has the crossings' delay models, pad and all always do)
# env:   LW_TB_SEEDS (default 1 2 3), DE25_TB_OUT (default tb/out/de25).  Needs Icarus Verilog 12 on PATH.
# CHF_FAULT plants a fault in lw_xfer, and the bench must end in FAILED: ack (its sender does not wait for the slow side) turns
# pad red, late (the word is captured after it is announced) osd and fio. dl shows an overrun in its own last case.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/slow; mkdir -p "$O"
HP=139682
iverilog -V 2>/dev/null | grep -q 'version 1[2-9]' || { echo "chf_slow.sh: needs Icarus Verilog 12" >&2; exit 2; }
# the benches' limits in simulated time are for 12 MHz and up: four times as long here, and nothing else changes
for f in lw_tb ocram_tb fio_tb; do
	sed -E '/"FAILED: timeout"/s/#([0-9_]+)/#(4.0 * \1)/' tb/$f.sv > "$O/$f.sv"
	[ "$(diff tb/$f.sv "$O/$f.sv" | grep -c '^>')" = "$(grep -c '"FAILED: timeout"' tb/$f.sv)" ] || { echo "FAIL chf_slow.sh: limit of $f"; exit 1; }
done
CDC=sys/lw_cdc.sv
case ${CHF_FAULT:-} in
	'') FS=;;
	ack) FS="s/assign s_busy = lwtg_r ^ ack_s;/assign s_busy = 1'b0;/";;
	late) FS='s/cap(\.clk(d_clk), \.en(take)/cap(.clk(d_clk), .en(d_v)/';;
	*) echo "chf_slow.sh: no fault $CHF_FAULT" >&2; exit 2;;
esac
if [ -n "$FS" ]; then
	CDC=$O/lw_cdc_$CHF_FAULT.sv; sed "$FS" sys/lw_cdc.sv > "$CDC"
	if cmp -s sys/lw_cdc.sv "$CDC"; then echo "FAIL chf_slow.sh: the fault changes nothing"; exit 2; fi
fi
XF="sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_mnt_wr.sv sys/ocram_osd_wr.sv sys/ocram_blk_req.sv"
OF="$O/ocram_tb.sv sys/hps_ocram_master.sv sys/ocram_axi.sv sys/ocram_arb.sv sys/ocram_evt_wr.sv sys/hps_ocram_rx.sv $XF $CDC sys/osd.v"
OD="-DMISTER_DE25 -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DMISTER_OCRAM_POLL=10 -DOCRAM_TB_SYS_HP_PS=$HP"
LF="$O/lw_tb.sv tb/lw_stub_atom.sv $CDC sys/hps_lw_bridge.sv sys/lw_sys_window.sv sys/lw_pad.sv sys/lw_evt.sv
	sys/lw_sector.sv sys/lw_lane.sv sys/lw_osd.sv sys/lw_blk_mux.sv sys/hps_io.sv sys/osd.v"
LD="-DMISTER_LW -DLW_TB_PROBES -DMISTER_LW_PAD -DMISTER_LW_EVT -DLW_TB_CDC -DLW_TB_SYS_HP_PS=$HP"
jobs=
for a in ${*:-osd fio dl pad}; do
	case $a in pad|all|*_plain|*_cdc) jobs="$jobs $a";; *) jobs="$jobs ${a}_plain ${a}_cdc";; esac
done
bad=0 n=0
for j in $jobs; do
	c=; case $j in *_cdc) c=-DLW_TB_CDC;; esac
	case ${j%_*} in
		osd) set -- $OD $c -s ocram_tb $OF;;
		fio) set -- $OD $c -DMISTER_OCRAM_FIO -DMISTER_LW -s ocram_tb $OF sys/lw_lane.sv sys/hps_io.sv;;
		dl) set -- -DMISTER_LW -DMISTER_LW_LANE -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DFIO_TB_GAP=4 -DFIO_TB_WIDE=1 \
			-DFIO_TB_SYS_HP_PS=$HP $c -s fio_tb "$O/fio_tb.sv" tb/golden/gold_lw_lane.sv sys/lw_lane.sv sys/hps_ocram_rx.sv $XF \
			$CDC sys/hps_io.sv;;
		pad) set -- $LD $LF;;
		all) set -- $LD -DMISTER_LW_OSD -DMISTER_LW_SECTOR_SLOT=1 -DMISTER_LW_LANE $LF;;
		*) echo "chf_slow.sh: no bench $j" >&2; exit 2;;
	esac
	iverilog -g2012 -I sys -I tb -o "$O/$j.vvp" "$@" > "$O/$j.err" 2>&1 || { echo "FAIL $j: does not compile"; head -20 "$O/$j.err"; exit 1; }
	for s in ${LW_TB_SEEDS:-1 2 3}; do vvp -n "$O/$j.vvp" +lw_seed="$s" > "$O/$j.$s.log" 2>&1 & done; wait
	for s in ${LW_TB_SEEDS:-1 2 3}; do
		l=$O/$j.$s.log; n=$((n + 1)); r=$(grep -E '^(PASSED|FAILED)' "$l" | tail -1)
		case $r in "PASSED: "*) if grep '^FAIL' "$l"; then bad=$((bad + 1)); r="FAILED, though its last line passes"; fi;;
			*) bad=$((bad + 1)); grep '^FAIL' "$l" | head -20; tail -n 2 "$l";; esac
		echo "$j seed $s: ${r:-no result} $(sed -n 's/^-- clk_sys \(.*\)/(clk_sys \1)/p' "$l" | head -1)"
	done
done
[ $bad = 0 ] && echo "PASSED: chf_slow, $n runs at half period $HP ps" || { echo "FAILED: chf_slow, $bad of $n runs"; exit 1; }
