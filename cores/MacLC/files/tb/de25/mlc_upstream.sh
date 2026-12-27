#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own benches (verilator/tb_*.v), each built from the DE10-Nano's text and from the DE25-Nano's: the second must
# print what the first prints. tb_icache_seam's chip model answers one clock sooner for the DE25, whose capture is at E5
# and not E5.5; tb_dl_cpu_seam runs on rtl/sdram.v through mlc_dl_ram.sv. Benches left out, and why: de25/NOTES.md, "Owed
# before the first build". Needs Verilator 5.
# usage: bash tb/de25/mlc_upstream.sh [BENCH...]   env: DE25_TB_OUT; MLC_TIME, seconds for one bench (7200; tb_ism_sony is the long one)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mlc_upstream; mkdir -p "$O"; O=$(cd "$O" && pwd)
FLP="rtl/swim.v rtl/floppy.v rtl/mfm_track_encoder.v rtl/floppy_track_encoder.v rtl/floppy_sd.v"
SCC="rtl/scc.v rtl/uart/txuart.v rtl/uart/rxuart.v"
want="$*"; rc=0; ran=0
build() { # name, top, files and options
	n=$1; t=$2; shift 2
	verilator --binary -j 4 -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD --timescale 1ns/1ps -Irtl -Iverilator \
		--Mdir "$O/$n" --top-module "$t" "$@" > "$O/$n.build" 2>&1 || { tail -20 "$O/$n.build"; return 1; }
	r=0; (cd verilator && timeout "${MLC_TIME:-7200}" "$O/$n/V$t") > "$O/$n.log" 2>&1 || r=$?
	[ $r != 124 ] || { echo "$n: stopped after ${MLC_TIME:-7200} s"; return 1; }
	grep -v 'Verilator\|^- ' "$O/$n.log" > "$O/$n.txt" || true
}
both() { # bench, files and options
	t=$1; shift
	[ -z "$want" ] || case " $want " in *" $t "*) ;; *) return 0;; esac
	ran=$((ran + 1))
	build $t.de10 $t verilator/$t.v "$@" & p=$!
	if ! build $t.de25 $t +define+MISTER_DE25 verilator/$t.v "$@" || ! wait $p; then
		echo "$t: FAIL, not built or not finished"; rc=1; return 0
	fi
	if [ ! -s "$O/$t.de10.txt" ]; then echo "$t: FAIL, it printed nothing"; rc=1
	elif cmp -s "$O/$t.de10.txt" "$O/$t.de25.txt"; then echo "$t: the same ($(grep '[g-zG-Z]' "$O/$t.de25.txt" | tail -n 1))"
	else echo "$t: DIFFERENT"; diff "$O/$t.de10.txt" "$O/$t.de25.txt" | head; rc=1; fi
}
both tb_ariel       rtl/ariel_ramdac.sv
both tb_fetch_cache +define+SIMULATION rtl/fetch_cache.sv
both tb_scsi_pf     de25/rtl/ram_a5.sv rtl/scsi.v
both tb_pds_enet    verilator/sim_ddr3.v rtl/pds/pds_enet.sv
both tb_scc_baud    $SCC
both tb_scc_midi    $SCC
both tb_disk_swap   rtl/floppy.v rtl/mfm_track_encoder.v rtl/floppy_track_encoder.v rtl/floppy_sd.v
both tb_mfm_idcensus +define+SIMULATION rtl/mfm_track_encoder.v
both tb_gcr_read    +define+SIMULATION $FLP
both tb_ism_step    +define+SIMULATION $FLP
both tb_ism_sony    +define+SIMULATION $FLP
# the fetch cache against the real controller, with and without the fault it was written for
if [ -z "$want" ] || [[ " $want " == *" tb_icache_seam "* ]]; then
	ran=$((ran + 1)); t=tb_icache_seam
	sed "s/rd_lat  <= 2'd2;/rd_lat  <= 2'd1;/" verilator/$t.v > "$O/$t.v"
	! cmp -s "$O/$t.v" verilator/$t.v || { echo "$t: FAIL, the model was not changed"; rc=1; }
	S="+define+MISTER_DE25 +define+TB_NO_TRISTATE $O/$t.v rtl/sdram.v sys/de25/de25_sdram_clk.sv"
	# shellcheck disable=SC2086
	{ build $t.de25 $t $S && build $t.neg $t +define+SDRAM_NO_DONE_LEVEL_FIX $S; } || rc=1
	grep -q 'RESULT: PASS' "$O/$t.de25.log" && echo "$t: PASS" || { echo "$t: FAIL"; rc=1; }
	! grep -q 'RESULT: PASS' "$O/$t.neg.log" && echo "$t: the old fault is caught" || { echo "$t: FAIL, the old fault passed"; rc=1; }
fi
# the CPU against the download port on the real controller, and with the old top level's shared nets, which must fail
if [ -z "$want" ] || [[ " $want " == *" tb_dl_cpu_seam "* ]]; then
	ran=$((ran + 1)); t=tb_dl_cpu_seam
	# the bench starts its traffic when the start-up is over: upstream's stand-in memory has none
	sed 's/^	reset = 0;/	reset = 0; wait(dut.u.reset == 0);/' verilator/$t.v > "$O/$t.v"
	! cmp -s "$O/$t.v" verilator/$t.v || { echo "$t: FAIL, the wait was not put in"; rc=1; }
	S="+define+MISTER_DE25 +define+TB_NO_TRISTATE $O/$t.v tb/de25/mlc_dl_ram.sv rtl/sdram.v sys/de25/de25_sdram_clk.sv"
	# shellcheck disable=SC2086
	{ build $t.de25 $t $S && build $t.neg $t +define+TB_LEGACY_MUX $S; } || rc=1
	grep -q 'RESULT: PASS' "$O/$t.de25.log" && echo "$t: PASS" || { echo "$t: FAIL"; rc=1; }
	grep -q 'STALE/WRONG DATA' "$O/$t.neg.log" && echo "$t: the old fault is caught" || { echo "$t: FAIL, the old fault passed"; rc=1; }
fi
[ $ran -gt 0 ] || { echo "no such bench"; rc=1; }
[ $rc = 0 ] && echo "mlc_upstream: PASS ($ran benches)" || echo "mlc_upstream: FAIL"
exit $rc
