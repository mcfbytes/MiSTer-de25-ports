#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The video card, both texts side by side, clock by clock; then planted faults, which must fail. PCjr.sv's own video stages
# are not in it (de25/NOTES.md, "Video"). Needs verilator 5 on PATH. usage: tb/de25/pcjr_video.sh [MODES]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_video; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
command -v verilator >/dev/null || { echo "pcjr_video.sh: needs verilator" >&2; exit 2; }
S="rtl/video/cga.v rtl/video/cga_sequencer.v rtl/video/cga_pixel.sv rtl/video/cga_attrib.v rtl/video/UM6845R.v rtl/video/video_scandoubler.v"
# shellcheck disable=SC2086
python3 -I tb/de25/pcjr_pair.py "$O/de10.sv" de10 $S
# shellcheck disable=SC2086
python3 -I tb/de25/pcjr_pair.py "$O/de25.sv" de25 $S
# Quartus 17 takes a net written in always_comb; verilator does not
sed -i 's/^    output\[3:0\] video$/    output logic [3:0] video/' "$O/de10.sv"
grep -q '^    output logic \[3:0\] video$' "$O/de10.sv" || { echo "FAILED: pcjr_video, cga_pixel's port was not found"; exit 1; }
cp rtl/video/cga.hex "$O/"
mk() { # DIR DE25-TEXT
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style --top-module pcjr_video_tb \
		-Mdir "$1" -o tb tb/de25/pcjr_video_tb.sv "$O/de10.sv" "$2" > "$1.log" 2>&1
}
f=0
mk "$O/good" "$O/de25.sv" || { tail -20 "$O/good.log"; echo "FAILED: pcjr_video, does not build"; exit 1; }
r=$(cd "$O" && ./good/tb +n="${1:-40}" 2>&1) || :; echo "$r"; echo "$r" | grep -q '^OK$' || f=1
(cd "$O" && ./good/tb +n=14 2>&1) | grep -q '^OK$' || { echo "FAIL the unchanged text at the faults' run length"; f=1; }
plant() { # NAME SED
	sed "$2" "$O/de25.sv" > "$O/bad.sv"
	if cmp -s "$O/bad.sv" "$O/de25.sv"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	rm -rf "$O/bad"; mk "$O/bad" "$O/bad.sv" || { echo "FAIL fault '$1' does not build"; f=1; return; }
	case $(cd "$O" && ./bad/tb +n=14 2>/dev/null | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "vertical sync one line early" 's/VSYNC <= vsync_delay_line\[7 - crt_v_offset\]/VSYNC <= vsync_delay_line[6 - crt_v_offset]/'
plant "block characters blank below row 7" "s/cr_blank <= (row_addr > 5'd7) & ~pattern_chr/cr_blank <= (row_addr > 5'd7)/"
plant "a scan doubler that reads the half it writes" 's/linebuf\[{~buf_wr, hcount_fast}\]/linebuf[{buf_wr, hcount_fast}]/'
[ $f = 0 ] && echo "PASSED: pcjr_video" || { echo "FAILED: pcjr_video"; exit 1; }
