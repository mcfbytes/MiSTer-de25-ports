#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The region switch (de25/rtl/pll.sv) under traffic (sgb_clksw_tb.sv), over the two PLLs' phases; then planted faults.
# usage: tb/de25/sgb_clksw.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sgb_clksw
command -v iverilog >/dev/null 2>&1 || { echo "tb/de25/sgb_clksw.sh: needs Icarus Verilog (iverilog, vvp)" >&2; exit 2; }
mkdir -p "$O"
fails=0
bench() { # NAME PLL_FILE PARAMS...
	n=$1 f=$2; shift 2; P=""
	for p in "$@"; do P="$P -Psgb_clksw_tb.$p"; done
	: > "$O/$n.log"
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s sgb_clksw_tb -o "$O/sim.vvp" tb/de25/sgb_clksw_tb.sv tb/de25/sgb_clk_models.sv tb/de25/sgb_sdram_model.sv de25/rtl/sdram_a5.sv \
		sys/de25/de25_sdram_clk.sv "$f" > "$O/$n.cc" 2>&1 || { cat "$O/$n.cc"; return 1; }
	vvp -n "$O/sim.vvp" > "$O/$n.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$n.log"
}
S=de25/rtl/pll.sv
for v in 0 1234 4400 9100; do
	if bench "v$v" $S "START=$v" "SEED=$((v + 1))"; then echo "ok   v$v: $(grep switches "$O/v$v.log")"
	else echo "FAIL v$v"; tail -14 "$O/v$v.log"; fails=$((fails + 1)); fi
done
nf=0
while IFS='|' read -r name expr; do
	case $name in ''|'#'*) continue;; esac
	nf=$((nf + 1))
	sed "$expr" $S > "$O/f_$name.sv"
	if cmp -s $S "$O/f_$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if bench "fault_$name" "$O/f_$name.sv" SWITCHES=8; then echo "FAIL fault $name: not caught"; fails=$((fails + 1))
	else echo "ok   fault $name: caught ($(grep -m1 '^FAIL' "$O/fault_$name.log"))"; fi
done <<'F'
no_drain|s/cnt >= 16'd64 \&\& (&idle_n)/1'b1/
no_ddr_wait|s/ \& (&idle_n)//;s/ && (&idle_n)//
raw_mux|s/a \& a2;/a \& en_a;/;s/b \& b2;/b \& en_b;/
vid_free|s/~(tv1 ^ tv2) \& ~vcnt\[0\]/~vid_div/
relock|s/en_sys <= 2'b00;/en_sys <= 2'b00; locked <= 1'b0;/
F
[ $fails -eq 0 ] && echo "PASSED: sgb_clksw, $nf planted faults caught" || { echo "FAILED: sgb_clksw ($fails)"; exit 1; }
