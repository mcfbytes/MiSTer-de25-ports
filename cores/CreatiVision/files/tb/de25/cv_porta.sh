#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Port A's keeper (cv_porta_tb.sv), and that the bench's copy of the DE25 text is still rtl/cr_top.sv's.
# Two planted faults must fail.
# usage: tb/de25/cv_porta.sh   needs Icarus 12 on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v iverilog >/dev/null || { echo "cv_porta.sh: needs iverilog" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for l in 'reg  [7:0] pa_keep = 8' 'wire [7:0] undriven_mask_a = ~pa_ddr & pa_keep;' \
	'wire [7:0] pa_mask = (pa_ddr & pia_pa) | undriven_mask_a;' 'always @(posedge clk) pa_keep <= pa_mask;'; do
	for f in rtl/cr_top.sv tb/de25/cv_porta_tb.sv; do
		grep -qF "$l" $f || { echo "FAILED: cv_porta, $f lacks: $l"; exit 1; }
	done
done
run() { # NAME DEFINES
	n=$1; shift
	iverilog -g2012 -DMISTER_DE25 "$@" -o "$O/cv_porta_$n.vvp" tb/de25/cv_porta_tb.sv rtl/pia6520.v
	vvp -n "$O/cv_porta_$n.vvp" > "$O/cv_porta_$n.log"
}
rc=0
run base; grep '^PASSED\|^FAILED' "$O/cv_porta_base.log" || rc=1
grep -q '^PASSED' "$O/cv_porta_base.log" || rc=1
for f in LEVEL FOLLOW; do
	run $f -DCV_FAULT_$f
	if grep -q '^FAILED' "$O/cv_porta_$f.log"; then echo "ok   fault $f caught"; else echo "FAIL fault $f not caught"; rc=1; fi
done
[ $rc = 0 ] && echo "PASSED: cv_porta.sh" || { echo "FAILED: cv_porta.sh"; exit 1; }
