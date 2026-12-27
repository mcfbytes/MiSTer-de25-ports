#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The floppy's sector requests (rtl/fdd/fdd4.v, de25/NOTES.md "Floppies"): bk_fdd_tb.sv, then planted faults it must catch.
# usage: tb/de25/bk_fdd.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), BASE (default dbb4ffd)
# DE25_TB_BASEDIR: a directory with upstream's text, instead of the git history
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/bk_fdd.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
up() { if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/$1"; else git show "${BASE:-dbb4ffd}:$1"; fi; }
up rtl/fdd/fdd4.v | sed 's/^module fdd4 /module fdd4_ref /' > "$out/ref.v"
grep -q '^module fdd4_ref ' "$out/ref.v"
# the limits are 2^24 clocks (read) and 2^27 (write) at 96 MHz: 2^19 and 2^20 at the bench's 3 MHz
sed 's/hold_t\[24\]/hold_t[19]/; s/hold_t\[27\]/hold_t[20]/' rtl/fdd/fdd4.v > "$out/dut.v"
grep -q 'cap_data ? hold_t\[20\] : hold_t\[19\]' "$out/dut.v"
one() { # NAME DUT [+STOP]
	run "iverilog -g2012 -DMISTER_DE25 -s bk_fdd_tb -o $out/$1.vvp tb/de25/bk_fdd_tb.sv $2 $out/ref.v && vvp -n $out/$1.vvp $3" > "$out/$1.log" 2>&1 || :
	grep -q '^PASS' "$out/$1.log"
}
fail=0
one t "$out/dut.v" "" || fail=1
tail -14 "$out/t.log"
[ $fail = 0 ] || { echo "FAILED: bk_fdd; no planted fault was run"; exit 1; }
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$out/dut.v" > "$out/f$f.v"
	if cmp -s "$out/dut.v" "$out/f$f.v"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	one "f$f" "$out/f$f.v" +STOP & echo "$f $name" >> "$out/names"
done <<'F'
no_hold|s/assign      hold    = at_gate/assign      hold    = 1'b0 \& at_gate/
lba_moves|s/wr_go ? wr_lba : rd_lba/wr_go ? wr_lba : lba(no_trk, head, no_sec)/
no_late|s/|| cap_refuse) late <= 1'b1/|| cap_refuse) late <= 1'b0/
hold_without_want|s/(ack | wr_pending | want | read_sd)/(ack | wr_pending)/
no_write_gate|s/(cap_data ? cap_first : word_sectr == W_DATA_FIRST-1)/(!cap_data \&\& word_sectr == W_DATA_FIRST-1)/
no_wr_xfer|s/wr_xfer <= 1'b1/wr_xfer <= 1'b0/
overwrite|s/cap_drop <= wbuf_busy/cap_drop <= 1'b0/; s/(cap_first ? wbuf_busy : cap_drop)/1'b0/
F
wait
while read -r k name; do
	if grep -q '^PASS' "$out/f$k.log"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f$k.log" && grep -q '^  ' "$out/f$k.log"; then echo "ok   fault $name: $(grep -m1 '^  ' "$out/f$k.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f$k.log"; fail=1; fi
done < "$out/names"
[ $fail = 0 ] && echo "PASSED: bk_fdd, $f planted faults caught" || { echo "FAILED: bk_fdd"; exit 1; }
