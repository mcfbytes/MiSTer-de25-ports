#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/tvram_ddr_a5.sv against a plain memory (x68k_tvram_tb.sv) at three DDR latencies, then planted faults. The
# "wait" lines are for de25/NOTES.md, "Text RAM reads": they are measured, not judged.
# usage: tb/de25/x68k_tvram.sh [ACCESSES]   (default 20000)   needs iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/x68k_tvram; mkdir -p "$O"
command -v iverilog >/dev/null || { echo "x68k_tvram.sh: needs iverilog" >&2; exit 2; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Px68k_tvram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s x68k_tvram_tb -o "$O/$n.vvp" tb/de25/x68k_tvram_tb.sv "$d" de25/rtl/x68k_ram_a5.sv de25/rtl/ram_a5.sv \
		> "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL x68k_tvram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
for a in "l14 LAT=14" "l23 LAT=23" "l33 LAT=33" "s2 SEED=2" "nobusy BUSYP=0"; do
	# shellcheck disable=SC2086
	set -- $a
	run "$1" de25/rtl/tvram_ddr_a5.sv N="$N" "$2"
	echo "-- $2"; grep -v 'finish called' "$O/$1.log"; grep -q '^PASS' "$O/$1.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" de25/rtl/tvram_ddr_a5.sv > "$O/$1.sv"
	cmp -s de25/rtl/tvram_ddr_a5.sv "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=8000
	if w=$(grep -m1 -E 'expected|video lines' "$O/$1.log"); then echo "ok   fault $1 ($2): $w"; else echo "FAIL fault $1 ($2) was not seen: $(grep -v 'finish called' "$O/$1.log" | tail -1)"; fail=1; fi
}
fault upd  "a write does not reach the cache"     's/c_we = look_hit | ~look_wr;/c_we = 1'"'"'b0;/'
fault cpy  "a copy leaves its lines in the cache" 's/c_wa = {cpy_dst_l\[3:0\], cpy_count\[4:0\]};/c_wa = {~cpy_dst_l[3:0], cpy_count[4:0]};/'
fault kill "a stale prefetch is kept"             's/if (pf_mine) pf_kill/if (1'"'"'b0) pf_kill/'
fault tag  "a hit without its tag"                's/cq\[71\] \&\& cq\[70:64\] == look_a\[15:9\]/cq[71]/'
fault mix  "a prefetched word taken as the answer" 's/main_word = DDRAM_DOUT_READY \& ~pf_busy/main_word = DDRAM_DOUT_READY/'
[ $fail = 0 ] && echo "PASSED: x68k_tvram" || { echo "FAILED: x68k_tvram"; exit 1; }
