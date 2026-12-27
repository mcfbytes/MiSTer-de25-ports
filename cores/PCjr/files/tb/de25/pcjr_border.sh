#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# PCjr.sv's border blanking, cut out of both texts, behind the video card's: equal on every clock; then planted faults,
# which must fail. Needs verilator 5 on PATH; with CUT_ONLY=1 it only writes the texts. usage: tb/de25/pcjr_border.sh
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_border; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
S="rtl/video/cga.v rtl/video/cga_sequencer.v rtl/video/cga_pixel.sv rtl/video/cga_attrib.v rtl/video/UM6845R.v rtl/video/video_scandoubler.v"
for s in de10 de25; do
	# shellcheck disable=SC2086
	python3 -I tb/de25/pcjr_pair.py "$O/$s.sv" $s $S
	python3 -I tb/de25/pcjr_pair.py "$O/top_$s.sv" $s PCjr.sv
	python3 -I - "$O/top_$s.sv" $s >> "$O/$s.sv" <<'PYEOF'
import re, sys
t, side = open(sys.argv[1]).read(), sys.argv[2]
# the two always blocks, from their first line to the "end" at the same depth
def cut(first):
    m = re.findall(r'^    always ' + first + r'.*?^    end$', t, re.M | re.S)
    assert len(m) == 1, (first, len(m))
    return m[0]
a = cut(r'@\(posedge clk_28_636\)\n    begin\n        HBlank_del <=')
b = cut(r'@ \(posedge ce_pixel_cga\)' if side == 'de10' else r'@ \(posedge clk_28_636\) if \(clk_14_318 & ~ce_pixel_cga\)')
assert 'HBlank_fixed <=' in b and 'ce_pixel_cga <= clk_14_318' in a
if side == 'de10': b = b.replace('posedge ce_pixel_cga', 'posedge ce_late', 1)
print('''module border_%s(input wire clk_28_636, HSync, HSync_next, std_hsyncwidth, output reg ce_pixel_cga, HBlank_fixed);
    reg clk_14_318 = 1'b0;
    reg [14:0] HBlank_del;
    reg [10:0] HBlank_counter = 0;
    reg [1:0] HSync_del = 2'b01;
    wire HBlank = 1'b0;
    initial begin ce_pixel_cga = 1'b0; HBlank_fixed = 1'b1; end
    wire ce_late;
    assign #2 ce_late = ce_pixel_cga;
%s
%s
endmodule''' % (side, a, b))
PYEOF
done
sed -i 's/^    output\[3:0\] video$/    output logic [3:0] video/' "$O/de10.sv"    # as in pcjr_video.sh
grep -q '^    output logic \[3:0\] video$' "$O/de10.sv" || { echo "FAILED: pcjr_border, cga_pixel's port was not found"; exit 1; }
[ -z "${CUT_ONLY:-}" ] || { echo "pcjr_border: texts cut, nothing simulated"; exit 0; }
command -v verilator >/dev/null || { echo "pcjr_border.sh: needs verilator" >&2; exit 2; }
cp rtl/video/cga.hex "$O/"
mk() { # DIR DE25-TEXT
	verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style --top-module pcjr_border_tb \
		-Mdir "$1" -o tb tb/de25/pcjr_border_tb.sv "$O/de10.sv" "$2" > "$1.log" 2>&1
}
f=0
mk "$O/good" "$O/de25.sv" || { tail -20 "$O/good.log"; echo "FAILED: pcjr_border, does not build"; exit 1; }
r=$(cd "$O" && ./good/tb 2>&1) || :; echo "$r"; echo "$r" | grep -q '^OK$' || f=1
plant() { # NAME SED
	sed "$2" "$O/de25.sv" > "$O/bad.sv"
	if cmp -s "$O/bad.sv" "$O/de25.sv"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	rm -rf "$O/bad"; mk "$O/bad" "$O/bad.sv" || { echo "FAIL fault '$1' does not build"; f=1; return; }
	case $(cd "$O" && ./bad/tb 2>/dev/null | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "the sync before the edge" 's/HSync_del\[0\], HSync_next}/HSync_del[0], HSync}/'
plant "the other clock of the pixel" 's/if (clk_14_318 & ~ce_pixel_cga)/if (~clk_14_318 \& ce_pixel_cga)/'
[ $f = 0 ] && echo "PASSED: pcjr_border" || { echo "FAILED: pcjr_border"; exit 1; }
