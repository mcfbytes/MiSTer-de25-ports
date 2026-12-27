#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The region switch (de25/rtl/pll.sv, md_hold.sv, sdram_a5.sv) under traffic (md_clksw_tb.sv): three phases of the two
# PLLs, a machine that never stops, the generated intelclkctrl RTL if present (MD_CLKMUX_RTL), then planted faults.
# usage: tb/de25/md_clksw.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), MD_CLKMUX_RTL
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/md_clksw.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
bench() { # NAME PLL HOLD SDRAM MORE
	run "iverilog -g2012 -s md_clksw_tb -o $out/$1.vvp $5 tb/de25/md_clksw_tb.sv tb/de25/md_sdram_model.sv tb/de25/md_clk_models.sv sys/de25/de25_sdram_clk.sv $2 $3 $4 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1 || :
	grep -v 'finish called' "$out/$1.log" | tail -8 | sed "s/^/$1: /"
	grep -q '^PASS ' "$out/$1.log"
}
P=de25/rtl/pll.sv; H=de25/rtl/md_hold.sv; S=de25/rtl/sdram_a5.sv; T=md_clksw_tb
fail=0
bench v1234 $P $H $S "" || fail=1
bench v0    $P $H $S "-P $T.VID_START=0 -P $T.SEED=7" || fail=1
bench v5555 $P $H $S "-P $T.VID_START=5555 -P $T.SEED=3" || fail=1
bench deaf  $P $H $S "-P $T.DEAF=1 -P $T.SWITCHES=4 -P $T.SEED=5" || fail=1
if [ -n "${MD_CLKMUX_RTL:-}" ] && [ -f "$MD_CLKMUX_RTL" ]; then
	mod=$(sed -n 's/^module *\([a-z0-9_]*clkctrl[a-z0-9_]*\).*/\1/p' "$MD_CLKMUX_RTL" | head -1)
	{ cat "$MD_CLKMUX_RTL"; printf '\nmodule md_clkmux(input wire inclk0x, inclk1x, clkselect, output wire outclk);\n%s g(.inclk0x(inclk0x), .inclk1x(inclk1x), .clkselect(clkselect), .outclk(outclk));\nendmodule\n' "$mod"; } > "$out/gen.v"
	bench gen $P $H $S "-DMD_CLKMUX_GEN -P $T.VID_START=2222 -P $T.SEED=9 $out/gen.v" || fail=1
else echo "note: MD_CLKMUX_RTL not given: the selector is md_clk_models.sv's model only"; fi
n=0
while IFS='|' read -r name file expr; do
	n=$((n + 1)); src=de25/rtl/$file; sed "$expr" "$src" > "$out/f$n.sv"
	if cmp -s "$src" "$out/f$n.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	a=$P; b=$H; c=$S; case $file in pll.sv) a=$out/f$n.sv;; md_hold.sv) b=$out/f$n.sv;; *) c=$out/f$n.sv;; esac
	if bench "f_$name" "$a" "$b" "$c" "-P $T.SWITCHES=4" > /dev/null; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAILED\|^FAIL ' "$out/f_$name.log"; then echo "ok   fault $name: $(grep -m1 '^FAIL \|^CHIP\|wrong,' "$out/f_$name.log" | sed 's,.*download words; ,,' | cut -c1-120)"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f_$name.log"; fail=1; fi
done <<'F'
no_stop|pll.sv|s/ST_STOP: if (s_stop\[1\]/ST_STOP: if (1'b1/
no_park|pll.sv|s/ST_PARK: if (s_park\[1\])/ST_PARK: if (1'b1)/;s/ST_WAIT: if (cnt\[4:0\] == 5'd31)/ST_WAIT: if (1'b1)/
raw_mux|pll.sv|s/md_clkmux mux_sdr(.inclk0x(n2), .inclk1x(p2), .clkselect(sel), .outclk(outclk_2));/assign outclk_2 = sel ? p2 : n2;/
wrong_pll|pll.sv|s/mux_107(.inclk0x(n1), .inclk1x(p1)/mux_107(.inclk0x(n1), .inclk1x(n1)/
sdr_other|pll.sv|s/mux_sdr(.inclk0x(n2), .inclk1x(p2)/mux_sdr(.inclk0x(p2), .inclk1x(n2)/
no_quiet|md_hold.sv|s/stopped <= hs\[1\] \& (quiet == QUIET\[9:0\])/stopped <= hs[1]/
early_go|pll.sv|s/begin sel <= tgt;/begin hold <= 1'b0; sel <= tgt;/
F
[ $fail = 0 ] && echo "PASSED: md_clksw, $n planted faults caught" || { echo "FAILED: md_clksw"; exit 1; }
