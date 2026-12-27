#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/cart_sdram.sv against a strict chip model: the phase of de25/core_mhz in the four places the CPU's enable can
# have, a phase and round-trip table, and planted faults that must fail. Needs iverilog 12 or later, or DE25_TB_IMAGE.
# usage: tb/de25/pm_sdram.sh [--table]      env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "pm_sdram.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" \
		sh tb/de25/pm_sdram.sh "$@"
fi
P=$(sed 's/.*@\([0-9]*\)ps.*/\1/' de25/core_mhz)
mk() { rm -f "$1"; iverilog -g2012 -s tb -o "$1" tb/de25/pm_sdram_tb.sv tb/de25/pm_sdram_chip.sv "$2"; }
run() { vvp -n "$@" | grep -v 'finish'; }
mk "$O/pm_sdram.vvp" de25/rtl/cart_sdram.sv
if [ "${1:-}" = --table ]; then
	# round trip: the clock's way out and the data's way back together; the commands take as long as the clock
	for rt in 0 2000 4000 5500 7000 8500; do
		l="round trip $rt ps:"
		for p in 1000 2000 3000 5000 7000 9000 11000 13000 15000 17000 19000 21000 23000; do
			if run "$O/pm_sdram.vvp" +P=$p +TK=$((rt*3/5)) +TC=$((rt*3/5)) +TD=$((rt*2/5)) +N=2000 +KB=4 | grep -q '^OK'; then l="$l $p"; else l="$l -"; fi
		done; echo "$l"
	done; exit 0
fi
f=0
for ph in 0 1 2 3; do
	r=$(run "$O/pm_sdram.vvp" +P=$P +PH=$ph +SEED=$((ph + 1))); echo "$r"; echo "$r" | grep -q '^OK' || f=1
done
plant() { # NAME SED: the edited controller must differ and must fail
	sed "$2" de25/rtl/cart_sdram.sv > "$O/cart_bad.sv"
	if cmp -s "$O/cart_bad.sv" de25/rtl/cart_sdram.sv; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	mk "$O/pm_sdram_bad.vvp" "$O/cart_bad.sv"
	if run "$O/pm_sdram_bad.vvp" +P=$P +N=3000 +KB=8 | grep -q '^OK'; then echo "FAIL fault '$1' not caught"; f=1; else echo "ok   fault caught: $1"; fi
}
plant "read data taken a clock early" "s/STATE_READY = 3'd5/STATE_READY = 3'd4/"
plant "no start-up refresh"           's/(step >= 4.d3)  ? MODE_REF/(step >= 4'"'"'d3)  ? MODE_NOP/'
plant "start-up wait of 26 us"        "s/INIT_WAIT = 14'd10239/INIT_WAIT = 14'd1023/"
plant "no refresh in a download"      "s/ref_due = ref_cnt\[8\]/ref_due = 1'b0/"
plant "the kept word outlives a write" "s/last_v    <= 1'b0;/last_v    <= last_v;/"
plant "no wait in a download"          's/assign wr_busy = wr_stb | (wq != wk_s)/assign wr_busy = 1'"'"'b0/'
plant "bytes swapped in the mask"     's/{we \& ~a\[0\], we \& a\[0\]}/{we \& a[0], we \& ~a[0]}/'
[ $f = 0 ] && echo "PASSED: pm_sdram" || { echo "FAILED: pm_sdram"; exit 1; }
