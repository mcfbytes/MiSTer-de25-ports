#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/ddram.sv's DE25 form against a memory with random BUSY, then on the framework's own port, sys/de25/ddr_ll.sv
# (p3do_ddram_tb.sv). Then each planted fault must fail.
# usage: tb/de25/p3do_ddram.sh [STEPS]   needs verilator 5; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-3000}
O=$(mktemp -d "${TMPDIR:-/tmp}/p3do_ddram.XXXXXX"); trap 'rm -rf "$O"' EXIT
run() {   # NAME DDRAM VRAM N LL
	verilator --binary --timing -DMISTER_DE25 -DMISTER_LW -Wno-fatal -Wno-lint -GN="$4" -GLL="$5" --top-module p3do_ddram_tb --Mdir "$O/$1" -o sim \
		tb/de25/p3do_ddram_tb.sv "$2" de25/rtl/p3do_ram_a5.sv "$3" \
		sys/de25/ddr_ll.sv sys/de25/ddr_axi4.sv sys/lw_cdc.sv tb/de25/lp4b_emif_stub.sv > "$O/$1.log" 2>&1 ||
		{ tail -30 "$O/$1.log"; echo "FAIL p3do_ddram: $1 does not compile"; exit 1; }
	timeout 7000 "$O/$1/sim" > "$O/$1.out" 2>&1 || true
}
V=de25/rtl/p3do_vram_a5.sv
fail=0
for ll in 0 1; do
	run base$ll rtl/ddram.sv $V "$N" $ll; grep '^PASS\|^FAIL' "$O/base$ll.out" | tail -5; grep -q '^PASS' "$O/base$ll.out" || fail=1
done
LL=0
fault() {   # NAME WHAT FILE SED
	sed "$4" "$3" > "$O/$1.sv"
	cmp -s "$O/$1.sv" "$3" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	if [ "$3" = $V ]; then run "$1" rtl/ddram.sv "$O/$1.sv" 1000 $LL; else run "$1" "$O/$1.sv" $V 1000 $LL; fi
	m=$(grep -m1 '^FAIL' "$O/$1.out" | cut -c1-110 || true)
	if [ -z "$m" ] || grep -q '^PASS' "$O/$1.out"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2): $m"; fi
}
fault busy  "read data taken only without BUSY, as upstream" rtl/ddram.sv 's/DDRAM_BUSY \&\& !(DDRAM_DOUT_READY \&\& (state == .*))) begin/DDRAM_BUSY) begin/'
fault post  "a write refused under BUSY does not hold the bus" rtl/ddram.sv '/write_lpend \&\& !rst) write_lbusy <= 1/d; /write_rpend \&\& !rst) write_rbusy <= 1/d; s/ | ((write_lpend | write_rpend) \& (.*$/;/'
fault word  "a clear trusts the word on the RAM's output"    $V "s/wire          hit  = (la == w1);/wire          hit  = 1'b1;/"
fault blind "a row write clears one bit in 16"               $V 's/(hit | BLIND1)/hit/'
fault cut   "a reset drops the transfer, as upstream"        rtl/ddram.sv 's/^\t\tif (DDRAM_BUSY && !(DDRAM_DOUT_READY/\t\tif (rst \&\& !old_rst) state <= 0; else if (DDRAM_BUSY \&\& !(DDRAM_DOUT_READY/'
fault half  "a cut row leaves the second half's count"        rtl/ddram.sv "/if (rst) wpos <= '0;/d"
fault tag   "a reset leaves a line that was never loaded"    rtl/ddram.sv "/read_[lr]addr <= '1;/d"
fault twice "a BIOS word goes out twice, as upstream"        rtl/ddram.sv 's/ \&\& !io_write_pend \&\& !io_write_pend2) begin/ \&\& !io_write_pend) begin/'
fault wren  "a line buffer's write lasts as long as BUSY, as upstream" rtl/ddram.sv "/^\t\t{lcache_wren,rcache_wren} <= '0;/d"
fault stale "a write leaves the kept BIOS word"              rtl/ddram.sv 's/if (rst || io_write_busy || nvram_write_busy) io_rword_v <= 0;//'
LL=1
fault ll_cut "a reset drops the transfer, on ddr_ll"            rtl/ddram.sv 's/^\t\tif (DDRAM_BUSY && !(DDRAM_DOUT_READY/\t\tif (rst \&\& !old_rst) state <= 0; else if (DDRAM_BUSY \&\& !(DDRAM_DOUT_READY/'
[ $fail = 0 ] && echo "p3do_ddram: PASS" || { echo "p3do_ddram: FAIL"; exit 1; }
