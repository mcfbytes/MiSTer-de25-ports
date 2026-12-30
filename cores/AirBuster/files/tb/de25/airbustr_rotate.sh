#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# No lost write in the framebuffer: the wrapper, this core's rotation and the DDR owner with a long DDR stall in each
# frame (airbustr_rotate_tb.sv); then planted faults that must fail. usage: tb/de25/airbustr_rotate.sh   needs verilator; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/airbustr_rotate; mkdir -p "$O"; O=$(cd "$O" && pwd)
{ cat rtl/airbustr_reference_framebuffer.sv rtl/airbustr_ddr_owner.sv de25/rtl/airbustr_screen_rotate.v; sed -n '/^module screen_rotate/,/^endmodule/p' sys/arcade_video.v; } | tr -d '\r' > "$O/t.sv"
build() { verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -UVERILATOR -DMISTER_DE25=1 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-BLKANDNBLK \
		--timescale 1ps/1ps --top-module airbustr_rotate_tb --Mdir "$O/$1" -o sim tb/de25/airbustr_rotate_tb.sv "$2" > "$O/$1.err" 2>&1 || { grep -m9 Error "$O/$1.err"; echo "FAIL airbustr_rotate: $1 does not build"; exit 1; }; }
go() { timeout 600 "$O/$1/sim" $2 > "$O/log" 2>&1 || true; r=$(grep -m1 '^PASS\|^FAIL' "$O/log" || echo "no verdict: $(tail -1 "$O/log")"); }
fail=0
build t "$O/t.sv"
while read -r want rot stall; do
	go t "+rot=$rot +stall=$stall"
	case $want:$r in ok:PASS*|loses:FAIL*) echo "ok   ($want) $r";; *) echo "FAIL (wanted: $want) $r"; grep '^  ' "$O/log" || true; fail=1;; esac
done <<'F'
ok 0 0
ok 0 600
ok 0 5500
ok 1 0
ok 1 600
ok 1 5500
loses 0 8000
F
while IFS='|' read -r n a e; do
	sed -E "$e" "$O/t.sv" > "$O/f.sv"; cmp -s "$O/t.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	build f "$O/f.sv"; go f "$a"; case $r in FAIL*) echo "ok   fault $n: $r";; *) echo "FAIL fault $n was not seen: $r"; fail=1;; esac
done <<'F'
the DE10's queue of 64|+rot=0 +stall=600|s/ROT_FIFO_DEPTH=512/ROT_FIFO_DEPTH=64/
the framework's screen_rotate, which holds a write|+rot=1 +stall=5500|s/^ airbustr_screen_rotate rotate/ screen_rotate rotate/
the owner's queue without BUSY|+rot=0 +stall=600|s/(wire pop=!owner_load&&out_v)&&!ram_busy/\1/
the owner's queue read one word too far|+rot=0 +stall=0|s/count>CW'\(out_v\)/count!=0/
odd words in another buffer|+rot=1 +stall=0|s/assign write_address=.*/assign write_address=donor_address^29'h100000*donor_address[0];/
F
[ $fail = 0 ] && echo "airbustr_rotate: PASS" || { echo "airbustr_rotate: FAIL"; exit 1; }
