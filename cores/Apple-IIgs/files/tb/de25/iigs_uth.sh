#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/uthernet2.sv: with a card it is upstream's, clock for clock; without one it asks DDR for nothing, and the three words
# follow when a card comes (iigs_uth_tb.sv). Then planted faults.
# usage: tb/de25/iigs_uth.sh   needs verilator 5 (--timing), git   env: DE25_TB_OUT,
# DE25_TB_UPSTREAM (a directory with upstream's text at 7adecde, where there is no git history)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "iigs_uth.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/iigs_uth.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
D=rtl/uthernet2.sv; fail=0
{ if [ -n "${DE25_TB_UPSTREAM:-}" ]; then cat "$DE25_TB_UPSTREAM/$D"; else git show "7adecde:$D"; fi; } | sed 's/^module uthernet2/module uthernet2_ref/' > "$out/ref.sv"
grep -q '^module uthernet2_ref' "$out/ref.sv" || { echo "FAIL iigs_uth: no upstream text"; exit 1; }
one() { # DUT
	rm -rf "$out/o"
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style --x-assign 0 --x-initial 0 +define+MISTER_DE25 --top-module iigs_uth_tb \
		-Mdir "$out/o" "$1" "$out/ref.sv" tb/de25/iigs_uth_tb.sv > "$out/log" 2>&1 || { echo "BUILD failed" >> "$out/log"; return 1; }
	"$out/o/Viigs_uth_tb" > "$out/log" 2>&1 || return 1
	grep -q '^PASS' "$out/log" && ! grep -q '^FAIL' "$out/log"
}
one $D || fail=1
grep '^card\|^PASS\|^FAIL\|%Error\|^BUILD' "$out/log" | head
[ $fail = 0 ] || { echo "FAILED: iigs_uth, no fault planted"; exit 1; }
while IFS='|' read -r name want expr; do
	sed "$expr" $D > "$out/bad.sv"
	if cmp -s $D "$out/bad.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1
	elif one "$out/bad.sv" < /dev/null; then echo "FAIL fault $name: not caught"; fail=1
	elif l=$(grep -m1 "^FAIL $want" "$out/log"); then echo "ok   fault $name: $l"
	else echo "FAIL fault $name: other messages: $(head -3 "$out/log")"; fail=1; fi
done <<'F'
writes_without_a_card|a request without a card|s/op_init     <= {2{enable}};/op_init     <= 2'd3;/
words_never_sent|the words did not come|s/if (init_owed & enable) begin/if (1'b0) begin/
two_words_of_three|the words did not come|s/op_init   <= 2'd3;/op_init   <= 2'd2;/
other_answer|a request is not upstream's|s/ptr_inc == 16'h6000) ? 16'h4000/ptr_inc == 16'h6000) ? 16'h4001/
F
if [ $fail = 0 ]; then echo "PASSED: iigs_uth"; else echo "FAILED: iigs_uth"; exit 1; fi
