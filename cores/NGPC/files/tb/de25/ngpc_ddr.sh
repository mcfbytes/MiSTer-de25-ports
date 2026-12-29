#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/Mem/ddram.v's DE25 form on a DDR port that answers late and with BUSY high or low (ngpc_ddr_tb.sv), both channels at
# once; then its DE10 text on a port that gives data only while BUSY is low (must pass) and on this board's (must fail).
# usage: tb/de25/ngpc_ddr.sh [ACCESSES]   (default 20000 a channel)   needs iverilog; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=$(mktemp -d "${TMPDIR:-/tmp}/ngpc_ddr.XXXXXX"); trap 'rm -rf "$O"' EXIT
fail=0
run() {   # MACRO DUT PARAMS...
	m=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pngpc_ddr_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -D"$m" $P -s ngpc_ddr_tb -o "$O/t.vvp" tb/de25/ngpc_ddr_tb.sv "$d" || { echo "FAIL ngpc_ddr: does not compile"; exit 1; }
	timeout 300 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true
}
D=rtl/Mem/ddram.v
for x in 1 2 3; do
	run MISTER_DE25 $D N="$N" SEED=$x LAT=$((x * 40)) BUSY=$x; grep '^PASS\|^FAIL' "$O/t.log" || fail=1
	grep -q '^PASS' "$O/t.log" || fail=1
done
run DE10 $D N="$N" QUIET=1; grep -q '^PASS' "$O/t.log" && echo "ok   the DE10 text passes on a port that keeps its data for BUSY low" || { echo "FAIL the DE10 text"; cat "$O/t.log"; fail=1; }
must() { if grep -q '^FAIL' "$O/t.log"; then echo "ok   fault ($1) fails: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault ($1) was not seen"; fail=1; fi; }
run DE10 $D N=2000; must "the DE10 text on this board's port"
sed 's/if (active_ch2_q) ch2_ready_q <= 1/if (!active_ch2_q) ch2_ready_q <= 1/' $D > "$O/f.v"
cmp -s $D "$O/f.v" && { echo "FAIL the channel fault changes nothing"; fail=1; }
run MISTER_DE25 "$O/f.v" N=2000; must "the answer to the wrong channel"
[ $fail = 0 ] && echo "ngpc_ddr: PASS" || { echo "ngpc_ddr: FAIL"; exit 1; }
