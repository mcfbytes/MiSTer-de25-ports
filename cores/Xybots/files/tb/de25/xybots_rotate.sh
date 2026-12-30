#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The flipped picture at this core's pixel rates, with CRT Adjust off and at H-Size's ends, and with the scandoubler forced: no pixel may be lost on the DDR
# port that the project builds. A port slower than the pixels, and a queue that does not look at BUSY, must fail.
# usage: tb/de25/xybots_rotate.sh   needs verilator; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/xybots_rotate; mkdir -p "$O"; O=$(cd "$O" && pwd)
# a write takes 72 ns on the framework's normal port and 29 to 42 ns on the fast one
if grep -q '^set_global.*"MISTER_DE25_DDRAM_LL=1"' Xybots_DE25.qsf; then TW=42000; else TW=72000; fi
build() {   # NAME ARCADE_VIDEO.v
	verilator --binary --timing --no-assert -j 2 -O3 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --timescale 1ps/1ps \
		-DMISTER_DE25=1 -DMISTER_FB=1 -I. -Isys -Isys/de25 --top-module xybots_rotate_tb --Mdir "$O/$1" -o sim tb/de25/xybots_rotate_tb.sv "$2" \
		rtl/video/xybots_analog_adjust.sv rtl/video/crt_adjust.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -20; echo "FAIL xybots_rotate: does not build"; exit 1; }
}
fail=0
go() {   # WANT NAME BINARY ARGS...
	want=$1 name=$2 b=$3; shift 3
	r=$("$O/$b/sim" "$@" | grep -m1 '^PASS\|^FAIL' || echo "no verdict")
	case $want:$r in ok:PASS*|loses:FAIL*) echo "ok   $name ($want): $r";; *) echo "FAIL $name (wanted: $want): $r"; fail=1;; esac
}
V=sys/arcade_video.v
build t "$V"
for size in 99 0 15 -16; do
	go ok "size $size, a write in $TW ps, stalls" t +fsd=0 +size=$size +tw=$TW +stall=1
done
go ok "doubled (CRT Adjust is off then), a write in $TW ps, stalls" t +fsd=1 +size=99 +tw=$TW +stall=1
go loses "doubled, a write in 200 ns"    t +fsd=1 +size=99 +tw=200000
sed 's/(~wq_v | ~DDRAM_BUSY);/1;/' "$V" > "$O/f.v"; cmp -s "$V" "$O/f.v" && { echo "FAIL the fault changes nothing"; fail=1; }
build f "$O/f.v"
go loses "fault: BUSY not looked at"     f +fsd=1 +size=99 +tw=200000 +stall=1
[ $fail = 0 ] && echo "xybots_rotate: PASS" || { echo "xybots_rotate: FAIL"; exit 1; }
