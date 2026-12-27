#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# emu with a made-up package, pixel by pixel through both video modes (gnw_core_tb.sv), and planted faults.
# The LCD lights every segment here (one line of lcd.sv replaced): the picture then shows which runs of the mask are found.
# usage: tb/de25/gnw_core.sh [ARM...]   (needs verilator >= 5, python3)   env: DE25_TB_OUT (default tb/out/de25)
#        arms: full gap4 gap5   and the faults gap3 lost page fifo mask   (default: all)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gnw_core; mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
e = qfiles.parse('GameAndWatch_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
open(sys.argv[1] + '/files', 'w').write('\n'.join(f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')) + '\n')
open(sys.argv[1] + '/defs', 'w').write('\n'.join('-D' + x.value for x in e if x.kind == 'VERILOG_MACRO') + '\n')
PYEOF
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
sed 's/<= current_decay > DECAY_MIN_DISPLAY;/<= 1'"'"'b1;/' rtl/video/lcd.sv > "$O/lcd.sv"
cmp -s rtl/video/lcd.sv "$O/lcd.sv" && { echo "FAIL gnw_core: rtl/video/lcd.sv has another text"; exit 1; }
sed -n '/^module de25_clkgate/,/^endmodule/p' tb/de25/de25_stubs.sv > "$O/clkgate.sv"
fails=0
# build NAME [FILE SED]: the core, or with SED applied to FILE
build() {
	n=$1; f=${2:-}; rm -rf "${O:?}/${n:?}"; mkdir -p "$O/$n"
	l=$(sed "s#^rtl/video/lcd.sv\$#$O/lcd.sv#" "$O/files")
	if [ -n "$f" ]; then
		m="$O/$n/$(basename "$f")"; sed "$3" "$f" > "$m"
		cmp -s "$f" "$m" && { echo "FAIL gnw_core: fault $n changes nothing"; exit 1; }
		l=$(echo "$l" | sed "s#^$f\$#$m#")
	fi
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 4 -O3 -CFLAGS -O2 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint -Wno-style --timescale 1fs/1fs \
		$(cat "$O/defs") -I"$O" -I. -Isys --top-module gnw_core_tb --Mdir "$O/$n/obj" -o sim tb/de25/gnw_core_tb.sv \
		tb/de25/gnw_ram_model.sv sys/lw_cdc.sv sys/de25/de25_sdram_clk.sv "$O/clkgate.sv" $l > "$O/$n/build.log" 2>&1 ||
		{ grep -A3 '%Error\|error:' "$O/$n/build.log" | head -20; echo "FAIL gnw_core: $n does not build"; exit 1; }
}
# arm NAME DIR PATTERN PLUSARGS...: the log must have a line of PATTERN
arm() {
	n=$1 d=$2 p=$3; shift 3
	"$O/$d/obj/sim" "$@" > "$O/$n.out" 2>&1 || true
	grep -E '^(ok|FAIL|PASS|package|%Error)' "$O/$n.out" | sed 's/^/     /'; grep '^  ' "$O/$n.out" | head -3 || true
	if grep -qE "$p" "$O/$n.out"; then echo "ok   $n"; else echo "FAIL $n: no line of '$p'"; tail -3 "$O/$n.out"; fails=$((fails + 1)); fi
}
BAD='^FAIL [0-9x]*: .* [1-9][0-9]* wrong pixels'
[ $# -gt 0 ] || set -- full gap4 gap5 gap3 lost page fifo mask
case " $* " in *" full "*|*" gap"*|*" lost "*) build core;; esac
for a in "$@"; do case $a in
	full) arm full core '^PASS' +gap=7;;
	gap4) arm gap4 core '^PASS' +gap=4 +quick;;
	gap5) arm gap5 core '^PASS' +gap=5 +quick;;
	gap3) arm gap3 core '^FAIL 360x240: .* artwork flag 0' +gap=3 +quick;;
	lost) arm lost core '^FAIL 360x240: .* artwork flag 0' +gap=7 +short=1000 +quick;;
	page) build page de25/rtl/sdram_burst.sv 's/burst_addr <= p0_addr_current\[SETTING_COLUMN_BITS-1:0\];/burst_addr <= 10'"'"'d0;/'
		arm page page "$BAD" +quick;;
	fifo) build fifo de25/rtl/video_packet_fifo.sv 's/\.address_b(rnext\[AW-1:0\])/.address_b(rptr[AW-1:0])/'
		arm fifo fifo '^FAIL [0-9x]*: ' +quick;;
	mask) build mask de25/rtl/mask_rom.sv 's/^always @(posedge clock) q <= ram_q;/reg [39:0] q1; always @(posedge clock) begin q1 <= ram_q; q <= q1; end/'
		arm mask mask "$BAD" +quick;;
	*) echo "no arm $a"; exit 2;;
esac; done
[ $fails = 0 ] && echo "PASSED gnw_core: $*" || { echo "FAILED gnw_core: $fails"; exit 1; }
