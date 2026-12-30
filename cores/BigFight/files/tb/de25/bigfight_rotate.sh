#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The turned picture at this core's pixel rates, plain, doubled and with HQ2x: no frame may be lost on the DDR port that the project builds, and
# the queue in its block RAM must be the DE10 text's on every clock (bigfight_rotate_tb.sv). A slower port and planted faults must fail.
# usage: tb/de25/bigfight_rotate.sh   needs verilator, iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/bigfight_rotate; mkdir -p "$O"; O=$(cd "$O" && pwd)
# a write takes 72 ns on the framework's normal port and 29 to 42 ns on the fast one
if grep -q '^set_global.*"MISTER_DE25_DDRAM_LL=1"' BigFight_DE25.qsf; then TW=42000; else TW=72000; fi
iverilog -E -g2012 -DMISTER_DE25 -DBIGFIGHT_RAM_X -o "$O/de25.sv" rtl/bigfight_screen_rotate.sv de25/rtl/bigfight_ram_a5.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/bigfight_screen_rotate.sv
sed 's/^module bigfight_screen_rotate/&_de10/' "$O/de10.p" > "$O/de10.sv"
build() {   # NAME DUT
	verilator --binary --timing --no-assert -j 2 -O3 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --timescale 1ps/1ps \
		-DMISTER_DE25=1 -DMISTER_FB=1 -I. -Isys -Isys/de25 --top-module bigfight_rotate_tb --Mdir "$O/$1" -o sim tb/de25/bigfight_rotate_tb.sv "$2" "$O/de10.sv" \
		sys/arcade_video.v sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv \
		> "$O/$1.build" 2>&1 || { grep -A3 '%Error' "$O/$1.build" | head -20; echo "FAIL bigfight_rotate: does not build"; exit 1; }
}
fail=0
go() {   # WANT NAME BINARY ARGS...
	want=$1 name=$2 b=$3; shift 3
	r=$("$O/$b/sim" "$@" | grep -m1 '^PASS\|^FAIL' || echo "no verdict")
	case $want:$r in ok:PASS*|loses:FAIL*) echo "ok   $name ($want): $r";; *) echo "FAIL $name (wanted: $want): $r"; fail=1;; esac
}
build t "$O/de25.sv"
for fx in 0 2 1; do for tw in 29000 $TW; do
	go ok "fx $fx, a write in $tw ps, stalls" t +fx=$fx +tw="$tw" +stall=1
done; done
go ok    "HQ2x, the other way round"     t +fx=1 +ccw=1 +tw=$TW +stall=1
go ok    "HQ2x, half a turn"             t +fx=1 +flip=1 +tw=$TW +stall=1
go loses "HQ2x, the normal port's 72 ns" t +fx=1 +tw=72000
i=0
while IFS='|' read -r n e; do
	i=$((i + 1)); sed -E "$e" "$O/de25.sv" > "$O/f$i.sv"; cmp -s "$O/de25.sv" "$O/f$i.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	build "f$i" "$O/f$i.sv"; go loses "fault: $n" "f$i" +fx=1 +tw=$TW +stall=1
done <<'F'
BUSY not looked at|s/pop=count!=0 *&& *!DDRAM_BUSY/pop=count!=0/
no way round for a word just written|s/fwd <= we && wa == ra;/fwd <= 1'b0;/
the queue not read ahead|s/pop \? rdptr\+1'b1 : rdptr/rdptr/
F
[ $fail = 0 ] && echo "bigfight_rotate: PASS" || { echo "bigfight_rotate: FAIL"; exit 1; }
