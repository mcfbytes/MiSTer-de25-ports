#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The sync adjustments of rtl/video_sync.sv (tb/de25/pcw_sync_tb.sv). Upstream's text, read without MISTER_DE25, must fail
# at the negative ones: that is the fault this board's text corrects.
# usage: tb/de25/pcw_sync.sh   env: DE25_TB_OUT; verilator >= 5 on PATH
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pcw_sync.XXXXXX"); out=$(cd "$out" && pwd)
one() { # NAME [MACRO]
	verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style ${2:-} --top-module pcw_sync_tb -Mdir "$out/$1" \
		tb/de25/pcw_sync_tb.sv rtl/video_sync.sv > "$out/$1.log" 2>&1 && "$out/$1/Vpcw_sync_tb" > "$out/$1.run" 2>&1 || { grep '^%Error' "$out/$1.log" | head -5; }
}
one de25 -DMISTER_DE25; one up; fail=0
grep '^PASS\|^FAIL\|^BENCH' "$out/de25.run" || :
grep -q '^PASS' "$out/de25.run" || fail=1
if grep -q '^FAIL' "$out/up.run" && grep -q '^BENCH.*-' "$out/up.run"; then echo "ok   upstream's text: $(grep -m1 '^BENCH' "$out/up.run"); $(grep '^FAIL' "$out/up.run")"
else echo "FAIL upstream's text was expected to fail"; fail=1; fi
[ $fail = 0 ] && echo "PASSED: pcw_sync" || { echo "FAILED: pcw_sync"; exit 1; }
