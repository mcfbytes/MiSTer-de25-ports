#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge download at the build's MISTER_OCRAM_FIO_GAP, from the OCRAM download player to both copies of the image
# (ngpc_load_tb.sv), then faults that must fail: no back-pressure from the loader, and a wait that comes too late.
# usage: tb/de25/ngpc_load.sh   needs Icarus Verilog 12; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' NGPC_DE25.qsf)
[ -n "$GAP" ] || { echo "FAIL ngpc_load: no MISTER_OCRAM_FIO_GAP in NGPC_DE25.qsf"; exit 1; }
O=$(mktemp -d "${TMPDIR:-/tmp}/ngpc_load.XXXXXX"); trap 'rm -rf "$O"' EXIT
F="rtl/Mem/sdram.sv rtl/Mem/cart_sdram.sv rtl/Mem/ddram.v rtl/cart/ngp_cart_sdram.sv rtl/cart/ngp_cart_shadow_loader.sv
	rtl/cart/ngp_ddr_ch2_arbiter.sv sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv
	sys/ocram_bind.sv sys/ocram_blk_req.sv sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv sys/de25/de25_sdram_clk.sv"
run() {   # NAME LOADER PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pngpc_load_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 -DSYNTHESIS -DMISTER_LW -DMISTER_OCRAM -DMISTER_OCRAM_FIO -I sys $P -s ngpc_load_tb -o "$O/$n.vvp" \
		tb/de25/ngpc_load_tb.sv tb/de25/ngpc_sdram_model.sv "$d" $F > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL ngpc_load: $n does not compile"; exit 1; }
	timeout 300 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
R=rtl/cart/ngp_cart_rom.sv
for x in 1 2; do
	run "s$x" $R GAP="$GAP" SEED="$x"; cat "$O/s$x.log"; grep -q '^PASS' "$O/s$x.log" || fail=1
done
run slow $R GAP="$GAP" DDR_BUSY=127 WORDS=400 CART=1024; cat "$O/slow.log"; grep -q '^PASS' "$O/slow.log" || fail=1
fault() {   # NAME WHAT SED
	sed -E "$3" $R > "$O/$1.sv"
	cmp -s $R "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" GAP="$GAP" WORDS=400 CART=1024
	if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1 ($2) fails: $(grep -m1 '^FAIL' "$O/$1.log")"
	else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault nowait "no wait for a word in flight" 's/^([[:space:]]*)load_pending_q \|\| !load_ready_i\);/\11'"'"'b0);/'
fault late "the wait 4 clk_sys later" 's/assign ioctl_wait_o = (cart_download_w)/reg [3:0] lt = 0; wire lw_; always @(posedge clk_sys) lt <= {lt[2:0], lw_}; assign ioctl_wait_o = lt[3]; assign lw_ = \1/'
[ $fail = 0 ] && echo "ngpc_load: PASS" || { echo "ngpc_load: FAIL"; exit 1; }
