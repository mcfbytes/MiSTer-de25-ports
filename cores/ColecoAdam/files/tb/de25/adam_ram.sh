#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/adam_ram_a5.sv against upstream's four memory modules (adam_ram_tb.sv), the three ROM images included.
# The control: without the copy of the written byte, spramv must fail.
# usage: tb/de25/adam_ram.sh   needs verilator 5 (--timing)   env: DE25_TB_OUT, ADAM_BASE (a674b35), ADAM_BASEDIR (upstream's text in a directory)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "adam_ram.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/adam_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
up() { if [ -n "${ADAM_BASEDIR:-}" ]; then cat "$ADAM_BASEDIR/$1"; else git show "${ADAM_BASE:-a674b35}:$1"; fi; }
for f in rom.v spram.sv dpramv.sv bram.sv; do up "rtl/$f"; done |
	sed -E 's/^module (rom|spramv|dpramv|bram)\b/module \1_up/' > "$out/up.sv"
[ "$(grep -c '^module .*_up' "$out/up.sv")" = 4 ] || { echo "FAILED: adam_ram, upstream's modules were not found"; exit 1; }
one() { # NAME RAM_FILE
	verilator --binary --timing -j 1 -Wno-fatal -Wno-lint -Wno-style --top-module adam_ram_tb -Mdir "$out/$1" \
		tb/de25/adam_ram_tb.sv "$out/up.sv" "$2" de25/rtl/ram_a5.sv > "$out/$1.log" 2>&1 || { cat "$out/$1.log"; echo "FAILED: adam_ram, $1 did not build"; exit 1; }
	"$out/$1/Vadam_ram_tb" | grep '^PASS\|^FAIL'
}
fail=0
r=$(one real de25/rtl/adam_ram_a5.sv); echo "$r"; case $r in PASS*) ;; *) fail=1;; esac
sed 's/^assign q = wr_q ? data_q : ram_q;/assign q = ram_q;/' de25/rtl/adam_ram_a5.sv > "$out/s.sv"
r=$(one nocopy "$out/s.sv"); echo "control, no copy of the written byte, $r"; case $r in FAIL*) ;; *) fail=1;; esac
if [ $fail = 0 ]; then echo "PASSED: adam_ram"; else echo "FAILED: adam_ram"; exit 1; fi
