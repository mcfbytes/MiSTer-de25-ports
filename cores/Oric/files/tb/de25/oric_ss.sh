#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A savestate's way to DDR and back (oric_ss_tb.sv) at the DE10-Nano's read latency, at this board's and far above it.
# usage: tb/de25/oric_ss.sh   env: tb/de25/oric_iv.sh
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/oric_iv.sh
fail=0
for l in "4 4" "11 20" "40 400"; do
	set -- $l
	iv ss oric_ss_tb -P oric_ss_tb.LMIN="$1" -P oric_ss_tb.LVAR="$2" tb/de25/oric_ss_tb.sv rtl/snap_ss.v rtl/ddram.sv || fail=1
	echo "latency $1 to $(($1 + $2 - 1)) clocks: $(grep -m1 '^PASS\|^FAIL' "$out/ss.log")"
done
sed 's/SV_WR: if (ddr_ready)/SV_WR: if (1)/' rtl/snap_ss.v > "$out/f1.v"; cmp -s "$out/f1.v" rtl/snap_ss.v && fail=1
fault does_not_wait f1 oric_ss_tb tb/de25/oric_ss_tb.sv "$out/f1.v" rtl/ddram.sv || fail=1
[ $fail = 0 ] && echo "PASSED: oric_ss" || { echo "FAILED: oric_ss"; exit 1; }
