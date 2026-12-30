#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# d8_screen_rotate with this board's DDR port (dec8_rotate_tb.sv): nothing lost with the fast port and long stalls, HQ2x too; the DE10's
# queue of 256 and the normal port must lose, and each planted fault must fail.
# usage: tb/de25/dec8_rotate.sh   needs verilator; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/dec8_rotate; mkdir -p "$O"; O=$(cd "$O" && pwd)
build() { verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -DMISTER_DE25=1 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-BLKANDNBLK \
		--timescale 1ps/1ps --top-module dec8_rotate_tb --Mdir "$O/$1" -o sim tb/de25/dec8_rotate_tb.sv "$2" > "$O/$1.err" 2>&1 || { grep -m9 Error "$O/$1.err"; echo "FAIL dec8_rotate: $1 does not build"; exit 1; }; }
go() { # shellcheck disable=SC2086
	timeout 600 "$O/$1/sim" $2 > "$O/log" 2>&1 || true; r=$(grep -m1 '^PASS\|^FAIL' "$O/log" || echo "no verdict: $(tail -1 "$O/log")"); }
fail=0
build t rtl/d8_screen_rotate.sv
while IFS='|' read -r want a; do
	go t "$a"
	case $want:$r in ok:PASS*|loses:FAIL*) echo "ok   ($want) $a: $r";; *) echo "FAIL (wanted: $want) $a: $r"; grep '^  ' "$O/log" || true; fail=1;; esac
done <<'F'
ok|+fx=0 +tw=72000 +stall=0
ok|+fx=0 +tw=29000 +stall=6000
ok|+fx=0 +tw=42000 +stall=6000 +ccw=0
ok|+fx=0 +tw=29000 +stall=6000 +ll=1
ok|+fx=1 +tw=29000 +stall=0
ok|+fx=1 +tw=29000 +stall=1500
ok|+fx=1 +tw=42000 +stall=1000 +ccw=0
loses|+fx=1 +tw=72000 +stall=0
loses|+fx=0 +tw=29000 +stall=30000
F
while IFS='|' read -r n a e; do
	sed -E "$e" rtl/d8_screen_rotate.sv > "$O/f.sv"; cmp -s rtl/d8_screen_rotate.sv "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	build f "$O/f.sv"; go f "$a"; case $r in FAIL*) echo "ok   fault $n: $r";; *) echo "FAIL fault $n was not seen: $r"; fail=1;; esac
done <<'F'
the DE10's queue of 256|+fx=1 +tw=29000 +stall=1500|s/DEPTH=1024/DEPTH=256/
a write taken without a look at BUSY|+fx=0 +tw=29000 +stall=600|s/accept=head_valid \&\& !DDRAM_BUSY/accept=head_valid/
the next picture written into the shown buffer|+fx=0 +tw=29000 +stall=0|s/i_fb<=next_producer;/i_fb<=o_fb;/
F
[ $fail = 0 ] && echo "dec8_rotate: PASS" || { echo "dec8_rotate: FAIL"; exit 1; }
