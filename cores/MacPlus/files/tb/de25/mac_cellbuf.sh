#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/flp_cellbuf.sv, the FDHD's track buffer as bytes, beside upstream's bit-wide buffer on the same pins; then
# broken copies of it, each of which must fail. Needs iverilog 12 or later.
# usage: bash tb/de25/mac_cellbuf.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
w=${DE25_TB_OUT:-tb/out/de25}/mac_cellbuf; mkdir -p "$w"
src=de25/rtl/flp_cellbuf.sv
rc=0
run() { iverilog -g2012 -Ptb.SEED="$2" -s tb -o "$w/a.out" tb/de25/mac_cellbuf_tb.sv "$1" 2> "$w/err" || { cat "$w/err"; return 1; }; vvp -n "$w/a.out"; }
for s in 1 2 3; do
	run $src $s | tee "$w/log$s"
	grep -q '^PASS$' "$w/log$s" || { echo "mac_cellbuf: FAIL (the faults were not tried)"; exit 1; }
done
fault() { # name, sed expression
	sed -E "$2" $src > "$w/f.sv"
	cmp -s $src "$w/f.sv" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.sv" 1 > "$w/flog" || true
	if grep -q '^FAIL$' "$w/flog"; then echo "fault $1: caught"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "a byte on its way to the RAM is not forwarded" "s/\(pop \|\| \|\(q0m \& b_1\)\)/|(q0m \& b_1)/"
fault "a queued cell is not forwarded"                "s/a2 \| a1 \| a0 \| ag/ag/"
fault "the gathered byte is not forwarded"            "s/a2 \| a1 \| a0 \| ag/a2 | a1 | a0/"
fault "the last byte is never written"                "s/: b_idle\)/: 1'b0)/"
fault "a build does not wait for the queue"           "s/a_pend = a_we \| v0/a_pend = 1'b0/"
fault "a cell joins the entry that leaves"            "s/v0 \&\& !v1 \&\& !pop/v0 \&\& !v1/"
[ $rc = 0 ] && echo "mac_cellbuf: PASS" || echo "mac_cellbuf: FAIL"
exit $rc
