#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/vram.sv, over the framework's ram_a5.sv and a model of the RAM macro, against rtl/video/vram.v, clock by clock.
# Then planted faults, which must fail. Needs verilator 5 on PATH. usage: tb/de25/pcjr_vram.sh [CLOCKS]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcjr_vram; rm -rf "$O"; mkdir -p "$O"
command -v verilator >/dev/null || { echo "pcjr_vram.sh: needs verilator" >&2; exit 2; }
python3 -I tb/de25/pcjr_pair.py "$O/ref.sv" de10 rtl/video/vram.v
sed -i '/readmemh/d' "$O/ref.sv"
# only the RAMs this module uses: the rest of ram_a5.sv has forms of the macro the model does not serve
for m in a5_spram_sz a5_dpram_difclk; do sed -n "/^module $m /,/^endmodule/p" de25/rtl/ram_a5.sv; done > "$O/ram.sv"
mk() { # DIR VRAM
	verilator --binary --timing -j 2 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-PINMISSING \
		--top-module pcjr_vram_tb -Mdir "$1" -o tb tb/de25/pcjr_vram_tb.sv "$O/ref.sv" "$O/ram.sv" "$2" > "$1.log" 2>&1
}
f=0
mk "$O/good" de25/rtl/vram.sv || { tail -20 "$O/good.log"; echo "FAILED: pcjr_vram, does not build"; exit 1; }
r=$("$O/good/tb" +n="${1:-200000}" 2>&1) || :; echo "$r"; echo "$r" | grep -q '^OK$' || f=1
"$O/good/tb" +n=20000 2>&1 | grep -q '^OK$' || { echo "FAIL the unchanged text at the faults' run length"; f=1; }
plant() { # NAME SED
	sed "$2" de25/rtl/vram.sv > "$O/bad.sv"
	if cmp -s "$O/bad.sv" de25/rtl/vram.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	rm -rf "$O/bad"; mk "$O/bad" "$O/bad.sv" || { echo "FAIL fault '$1' does not build"; f=1; return; }
	case $("$O/bad/tb" +n=20000 2>/dev/null | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "the CPU's output not held through a write" 's/ra <= ena & ~wea/ra <= ena/'
plant "the picture's output not held" "s/rb <= enb/rb <= 1'b1/"
plant "a write without its enable" 's/we = ena & wea/we = wea/'
[ $f = 0 ] && echo "PASSED: pcjr_vram" || { echo "FAILED: pcjr_vram"; exit 1; }
