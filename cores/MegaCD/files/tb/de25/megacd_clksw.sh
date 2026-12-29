#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The region switch (de25/rtl/pll.sv) under SDRAM traffic (megacd_clksw_tb.sv) at swept PLL phases, then planted faults.
# usage: tb/de25/megacd_clksw.sh   needs iverilog >= 12; env MM_CLKMUX_RTL: the generated intelclkctrl RTL, run too
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/megacd_clksw.XXXXXX"); trap 'rm -rf "$O"' EXIT
sed '/^module megacd_sdram_tb/,$d' tb/de25/megacd_sdram_tb.sv > "$O/client.sv"
SRC="tb/de25/megacd_clksw_tb.sv $O/client.sv tb/de25/megacd_sdram_model.sv tb/de25/megacd_clk_models.sv sys/de25/de25_sdram_clk.sv"
bench() { # NAME PLL SDRAM ARGS...
	bn=$1 bp=$2 bs=$3; shift 3
	# shellcheck disable=SC2086
	iverilog -g2012 "$@" -s megacd_clksw_tb -o "$O/$bn.vvp" $SRC "$bp" "$bs" > "$O/$bn.err" 2>&1 ||
		{ grep -m5 error "$O/$bn.err"; echo "FAILED megacd_clksw: $bn does not compile"; exit 1; }
	vvp -n "$O/$bn.vvp" > "$O/$bn.log" 2>&1 || true
	grep -q '^PASS' "$O/$bn.log"
}
P=de25/rtl/pll.sv S=de25/rtl/sdram_a5.sv r=0
T=megacd_clksw_tb
show() { sed "s/^/[$1] /" "$O/$1.log" | grep 'switches\|PASS\|FAIL'; }
bench a $P $S || r=1; show a
bench b $P $S -P$T.VID_START=0 -P$T.SEED=7 -P$T.FIRST_PAL=1 || r=1; show b
bench c $P $S -P$T.VID_START=4400 -P$T.SEED=3 || r=1; show c
bench d $P $S -P$T.VID_START=7777 -P$T.SEED=11 || r=1; show d
g=${MM_CLKMUX_RTL:-}
if [ -f "$g" ]; then
	m=$(sed -n 's/^module *\(mm_clkmux_intelclkctrl[A-Za-z0-9_]*\).*/\1/p' "$g" | head -1)
	printf 'module mm_clkmux(input wire inclk0x, inclk1x, clkselect, output wire outclk);\n%s g(.inclk0x(inclk0x), .inclk1x(inclk1x), .clkselect(clkselect), .outclk(outclk));\nendmodule\n' "$m" > "$O/w.v"
	SRC="$SRC $g $O/w.v"
	bench gen $P $S -DMM_CLKMUX_GEN -P$T.VID_START=2222 -P$T.SEED=5 || r=1; show gen
else echo "note: no generated intelclkctrl RTL (MM_CLKMUX_RTL): the model only"; fi
[ -f "$g" ] && SRC=${SRC% "$g"*}
n=0
while IFS='|' read -r name f e; do
	n=$((n + 1)); sed "$e" "$f" > "$O/f$n.sv"
	if cmp -s "$f" "$O/f$n.sv"; then echo "FAIL fault $name: nothing planted"; r=1; continue; fi
	p=$P s=$S; if [ "$f" = $P ]; then p=$O/f$n.sv; else s=$O/f$n.sv; fi
	if bench "f$n" "$p" "$s" -P$T.SWITCHES=8; then echo "FAIL fault $name: not caught"; r=1
	else echo "ok   fault $name caught ($(grep -m1 '^FAIL' "$O/f$n.log" | cut -c1-90))"; fi
done <<'F'
no_park|de25/rtl/pll.sv|s/if (!s_park\[1\]) cnt <= 7'd0;/if (1'b0) cnt <= 7'd0;/;s/cnt == 7'd31) begin sel/cnt == 7'd0) begin sel/
no_quiesce|de25/rtl/pll.sv|s/if (want != sel) begin quiesce <= 1'b1;/if (want != sel) begin/
early_release|de25/rtl/pll.sv|s/begin sel <= want; cnt/begin sel <= want; quiesce <= 1'b0; cnt/
unlock|de25/rtl/pll.sv|s/begin sel <= want; cnt/begin sel <= want; locked <= 1'b0; cnt/
parked_early|de25/rtl/sdram_a5.sv|s/parked <= q_s\[1\] \& (state == ST_IDLE);/parked <= q_s[0];/
F
[ $r = 0 ] && echo "PASS megacd_clksw.sh" || { echo "FAILED megacd_clksw.sh"; exit 1; }
