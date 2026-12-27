#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The tape signal generator against upstream's text (oric_cas_tb.sv): bit counts divided by 100 for many bytes, then the real ones.
# usage: tb/de25/oric_cas.sh   env: tb/de25/oric_iv.sh
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/oric_iv.sh
S='s/8707/87/g;s/15238/152/g;s/4354/43/g;s/6530/65/g'
M='s/module cas_sig_gen/module cas_ref/'
base rtl/cas_sig_gen.v "$M" > "$out/ref.v"; sed "$S" "$out/ref.v" > "$out/ref100.v"
sed "$S" rtl/cas_sig_gen.v > "$out/dut100.v"
fail=0
iv short oric_cas_tb tb/de25/oric_cas_tb.sv "$out/ref100.v" "$out/dut100.v" || fail=1; tail -4 "$out/short.log"
iv full oric_cas_tb -P oric_cas_tb.PSTART=1000000 -P oric_cas_tb.PRESET=2000000 -P oric_cas_tb.N=20000000 \
	tb/de25/oric_cas_tb.sv "$out/ref.v" rtl/cas_sig_gen.v || fail=1; tail -4 "$out/full.log"
sed 's/done_r & ~start/done_r/' "$out/dut100.v" > "$out/f1.v"; cmp -s "$out/f1.v" "$out/dut100.v" && fail=1
fault done_not_masked f1 oric_cas_tb tb/de25/oric_cas_tb.sv "$out/ref100.v" "$out/f1.v" || fail=1
sed 's/(en & ~start)/en/' "$out/dut100.v" > "$out/f2.v"; cmp -s "$out/f2.v" "$out/dut100.v" && fail=1
fault dout_not_masked f2 oric_cas_tb tb/de25/oric_cas_tb.sv "$out/ref100.v" "$out/f2.v" || fail=1
[ $fail = 0 ] && echo "PASSED: oric_cas" || { echo "FAILED: oric_cas"; exit 1; }
