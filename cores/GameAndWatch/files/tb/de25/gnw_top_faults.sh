#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Plants one fault for each kind of check of gnw_top.sh in a copy of the tree; each must fail, in the words given for it.
# usage: tb/de25/gnw_top_faults.sh   (needs what gnw_top.sh needs)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gnw_top_faults; mkdir -p "$O"; O=$(cd "$O" && pwd); R=$PWD
bad=0
# plant NAME FILE SED WORDS: SED changes FILE, and gnw_top.sh must fail with WORDS (a pattern) in its output
plant() {
	rm -rf "$O/tree"; mkdir -p "$O/tree/tb"
	cp -r GameAndWatch.sv GameAndWatch_DE25.* rtl de25 sys "$O/tree/"; cp -r tb/de25 "$O/tree/tb/"
	sed -i "$3" "$O/tree/$2"
	cmp -s "$2" "$O/tree/$2" && { echo "FAIL $1: the fault changes nothing"; bad=1; return; }
	(cd "$O/tree" && DE25_TB_OUT="$O/tree/out" sh tb/de25/gnw_top.sh) > "$O/$1.log" 2>&1 || true
	if grep -q '^gnw_top: FAIL' "$O/$1.log" && grep -qE "$4" "$O/$1.log"; then echo "ok   $1: seen"
	else echo "FAIL $1: not seen"; bad=1; fi
}
A='s/^  wire \[  1:0\] hps_buttons;/&\n'
plant undriven  GameAndWatch.sv "$A  wire ghost; wire ghost_or = |{ghost, status};/" "UNDRIVEN.*'ghost'"
plant double    GameAndWatch.sv "$A  wire twice; assign twice = status[1]; assign twice = status[2];/" 'multiple conflicting drivers.*twice'
plant truncated GameAndWatch.sv "$A  wire [3:0] cut = status[7:0] + 8'd1;/" 'WIDTHTRUNC.*cut'
plant implicit  GameAndWatch.sv "$A  assign no_such_net = status[1];/" 'no_such_net'
plant early     GameAndWatch.sv "$A  wire early = late_net; wire late_net = status[1];/" "'late_net' used before"
plant pin       rtl/gameandwatch.sv 's/^ *\.p0_data_available *(.*//' "PINMISSING.*'p0_data_available'"
plant port      GameAndWatch.sv 's/^  wire \[  1:0\] hps_buttons;/  wire [  2:0] hps_buttons;/' "WIDTH.*'buttons'"
plant pll       de25/rtl/video_pll_54.sv 's/de25_clkgate gate_vid/de25_clkgatx gate_vid/' 'de25_clkgatx'
[ $bad = 0 ] && { rm -rf "$O/tree"; echo "PASSED gnw_top_faults"; } || { echo "FAILED gnw_top_faults"; exit 1; }
