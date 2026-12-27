#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The SD card as Wild Commander reads it (the framework's sd_overlap_tb.sv), at the DE10-Nano's link speed and at slower ones: a new command
# while the host still answers the last read-ahead must get its own data. Sectors of 0.27, 0.64 and 1.4 ms; bytes and words.
# usage: tb/de25/tsconf_sd.sh [FILE]   FILE: the sd_card to test, sys/sd_card.sv by default
# env: DE25_TB_OUT (tb/out/de25). Needs Icarus Verilog 12
set -eu
cd "$(dirname "$0")/../.."
F=${1:-sys/sd_card.sv}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/tsconf_sd.XXXXXX"); trap 'rm -rf "$O"' EXIT
fail=0
for w in 0 1; do
	iverilog -g2012 -gno-strict-declaration -DMISTER_DE25=1 -Psd_overlap_tb.WIDE=$w -s sd_overlap_tb -o "$O/$w" tb/de25/sd_overlap_tb.sv "$F" 2> "$O/err" ||
		iverilog -g2012 -DMISTER_DE25=1 -Psd_overlap_tb.WIDE=$w -s sd_overlap_tb -o "$O/$w" tb/de25/sd_overlap_tb.sv "$F" || { echo "FAILED: tsconf_sd, no build"; exit 1; }
	while read -r bt poll a; do
		# shellcheck disable=SC2086
		vvp -n "$O/$w" +bt="$bt" +poll="$poll" $a > "$O/log" 2>&1 || :
		if grep -q '^PASS' "$O/log"; then echo "ok   $(grep '^sd_overlap_tb' "$O/log")"; else fail=1; cat "$O/log"; fi
	done <<'EOF'
520 40
1250 40 +wr=1
2800 40 +seed=2
2800 100 +wr=1 +seed=3
2800 600 +wr=1 +rst=1 +seed=4 +n=120
EOF
done
[ $fail = 0 ] && echo "PASSED: tsconf_sd, $F" || { echo "FAILED: tsconf_sd, $F"; exit 1; }
