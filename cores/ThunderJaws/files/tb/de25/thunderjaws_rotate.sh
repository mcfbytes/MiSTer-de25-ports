#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own turned picture (thunderjaws_rotate behind the real mixer and scan doubler) at each effect's pixel rate:
# no frame may be dropped on the port that the project builds (MISTER_DE25_DDRAM_LL), and the normal port must drop some with HQ2x.
# usage: tb/de25/thunderjaws_rotate.sh   needs verilator; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/thunderjaws_rotate; mkdir -p "$O"; O=$(cd "$O" && pwd)
grep -q '"MISTER_DE25_DDRAM_LL=1"' ThunderJaws_DE25.qsf || { echo "FAIL thunderjaws_rotate: the project does not build the fast port"; exit 1; }
build() {   # NAME ROTATE.sv
	verilator --binary --timing -j 2 -O3 -UVERILATOR -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --timescale 1ps/1ps \
		-DMISTER_DE25=1 -DMISTER_FB=1 -Isys -Isys/de25 --top-module thunderjaws_rotate_tb --Mdir "$O/$1" -o sim tb/de25/thunderjaws_rotate_tb.sv "$2" \
		rtl/framework/thunderjaws_video_output.sv rtl/framework/thunderjaws_crt.sv rtl/framework/thunderjaws_gamma.sv sys/video_freak.sv sys/math.sv \
		sys/arcade_video.v sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv > "$O/$1.build" 2>&1 ||
		{ grep -A3 '%Error' "$O/$1.build" | head -20; echo "FAIL thunderjaws_rotate: does not build"; exit 1; }
}
fail=0
go() {   # WANT NAME BINARY ARGS...
	want=$1 name=$2 b=$3; shift 3
	r=$("$O/$b/sim" "$@" | grep -m1 '^PASS\|^FAIL' || echo "no verdict")
	case $want:$r in ok:PASS*|drops:FAIL*) echo "ok   $name ($want): $r";; *) echo "FAIL $name (wanted: $want): $r"; fail=1;; esac
}
R=rtl/framework/thunderjaws_rotate.sv
build t "$R"
go ok    "1x, fast port, 42 ns, stalls"        t +fx=0 +tw=42000 +stall=1
go ok    "doubled, fast port, 42 ns, stalls"   t +fx=2 +tw=42000 +stall=1 +ccw=1
go ok    "HQ2x, fast port, 29 ns, stalls"      t +fx=1 +tw=29000 +stall=1
go ok    "HQ2x, fast port, 42 ns, stalls"      t +fx=1 +tw=42000 +stall=1
go ok    "1x, normal port, 72 ns, stalls"      t +fx=0 +tw=72000 +stall=1
go drops "HQ2x, normal port, 72 ns"            t +fx=1 +tw=72000
sed 's/head.marker || !ddram_busy/head.marker || 1/' "$R" > "$O/f.sv"; cmp -s "$R" "$O/f.sv" && { echo "FAIL the fault changes nothing"; fail=1; }
build f "$O/f.sv"
go drops "fault: BUSY not looked at"           f +fx=1 +tw=29000 +stall=1
[ $fail = 0 ] && echo "thunderjaws_rotate: PASS" || { echo "thunderjaws_rotate: FAIL"; exit 1; }
