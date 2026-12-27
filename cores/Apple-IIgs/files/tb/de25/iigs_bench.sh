#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Old text against new, each with planted faults that must fail:
#   slowram   de25/rtl/bram_a5.sv, and the slow RAM on one clock (iigs_slowram_tb.sv)
#   mcode     the 65C816's microcode from block RAM (iigs_mcode_tb.sv)
#   icache    the CPU's line cache with its lanes in de25/rtl/mlab_a5.sv (iigs_icache_tb.sv)
# usage: tb/de25/iigs_bench.sh [slowram] [mcode] [icache]   needs verilator 5 (--timing), git   env: DE25_TB_OUT,
# DE25_TB_UPSTREAM (a directory with upstream's text at 7adecde, where there is no git history)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "iigs_bench.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/iigs_bench.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
fail=0
up() { if [ -n "${DE25_TB_UPSTREAM:-}" ]; then cat "$DE25_TB_UPSTREAM/$1"; else git show "7adecde:$1"; fi; }
one() { # TOP FILES...
	top=$1; shift; rm -rf "$out/o"
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style --x-assign 0 --x-initial 0 +define+MISTER_DE25 \
		--top-module "$top" -Mdir "$out/o" "$@" > "$out/log" 2>&1 || { echo "FAIL build" >> "$out/log"; return 1; }
	"$out/o/V$top" > "$out/log" 2>&1 || return 1
	grep -q '^PASS' "$out/log" && ! grep -q '^FAIL' "$out/log"
}
good() { one "$@" || fail=1; grep '^PASS\|^FAIL\|%Error' "$out/log" | head -12; }
bad() { # NAME FILE SED-EXPRESSION TOP FILES... (FILE's copy is $out/bad.sv, given in FILES)
	n=$1; sed "$3" "$2" > "$out/bad.sv"; f=$2; shift 3
	if cmp -s "$f" "$out/bad.sv"; then echo "FAIL fault $n: the edit matched nothing"; fail=1; return; fi
	if one "$@"; then echo "FAIL fault $n: not caught"; fail=1
	elif grep -q 'FAIL build' "$out/log"; then echo "FAIL fault $n: did not build"; fail=1
	else echo "ok   fault $n: $(grep -m1 '^FAIL' "$out/log")"; fi
}
for t in ${*:-slowram mcode icache}; do case $t in
slowram)
	W=de25/rtl/bram_a5.sv; R=de25/rtl/ram_a5.sv; B=tb/de25/iigs_slowram_tb.sv
	good iigs_slowram_tb $R $W $B
	bad write_without_enable $W 's/wren_a & enable_a/wren_a/' iigs_slowram_tb $R "$out/bad.sv" $B
	bad output_not_held $W 's/assign q_b = en_b_d ? ram_b : hold_b/assign q_b = ram_b/' iigs_slowram_tb $R "$out/bad.sv" $B
	;;
mcode)
	P=rtl/65C816/P65C816_pkg.sv; M=rtl/65C816/mcode.sv; B=tb/de25/iigs_mcode_tb.sv
	up $M | sed 's/^module mcode *$/module mcode_ref/' > "$out/ref.sv"
	grep -q '^module mcode_ref' "$out/ref.sv" || { echo "FAIL iigs_bench: no upstream text"; exit 1; }
	good iigs_mcode_tb $P $M "$out/ref.sv" $B
	bad no_reset_row $M "s/if (RST_N == 1'b0) idle <= 1'b1;/if (RST_N == 1'b0) idle <= 1'b0;/" iigs_mcode_tb $P "$out/bad.sv" "$out/ref.sv" $B
	bad state_not_less_one $M "s/state2 = STATE - 4'd1/state2 = STATE/" iigs_mcode_tb $P "$out/bad.sv" "$out/ref.sv" $B
	;;
icache)
	C=rtl/sdram_cache.sv; L=de25/rtl/mlab_a5.sv; B=tb/de25/iigs_icache_tb.sv
	up $C | sed 's/^module sdram_cache /module sdram_cache_ref /' > "$out/ref.sv"
	grep -q '^module sdram_cache_ref' "$out/ref.sv" || { echo "FAIL iigs_bench: no upstream text"; exit 1; }
	good iigs_icache_tb $C $L "$out/ref.sv" $B
	bad lane_write_enable $C 's/lane_hi (\.clk(clk), \.we(we_hi)/lane_hi (.clk(clk), .we(we_lo)/' iigs_icache_tb "$out/bad.sv" $L "$out/ref.sv" $B
	bad lane_read_late $L 's/^assign q = mlab_mem\[ra\];/reg [W-1:0] r; always @(posedge clk) r <= mlab_mem[ra]; assign q = r;/' iigs_icache_tb $C "$out/bad.sv" "$out/ref.sv" $B
	;;
*) echo "iigs_bench.sh: no bench $t" >&2; exit 2;;
esac; done
if [ $fail = 0 ]; then echo "PASSED: iigs_bench"; else echo "FAILED: iigs_bench"; exit 1; fi
