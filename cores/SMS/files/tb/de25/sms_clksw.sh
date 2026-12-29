#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The PAL/NTSC clock switch (de25/rtl/pll.sv, sms_ce.sv, rtl/sdram.sv) under traffic, over several PLL phases and with
# either selector moving later than the other; then each planted fault must fail.
# usage: tb/de25/sms_clksw.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sms_clksw.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # PLL CE SDRAM PARAMETERS
	run "iverilog -g2012 -DMISTER_DE25=1 -s sms_clksw_tb -o $out/t.vvp $4 tb/de25/sms_clksw_tb.sv tb/de25/sms_sdram_model.sv tb/de25/sms_clk_models.sv $1 $2 $3 && vvp -n $out/t.vvp" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
P=de25/rtl/pll.sv; C=de25/rtl/sms_ce.sv; S=rtl/sdram.sv; fail=0; n=0
for v in "VID=0" "VID=1234" "VID=7777 DS1=600000" "VID=4400 DS0=600000" "VID=11003 DS1=19000" "VID=15001 DS0=19000"; do for s in 0 1; do
	n=$((n + 1)); one $P $C $S "$(for x in $v; do echo "-P sms_clksw_tb.$x"; done | tr '\n' ' ') -P sms_clksw_tb.SLOT10=$s -P sms_clksw_tb.SEED=$n" || fail=1
	grep -v 'finish\|warning' "$out/log" | tail -6
done; done
f=0
while IFS='|' read -r name file expr; do
	f=$((f + 1)); sed "$expr" "$file" > "$out/f.sv"
	if cmp -s "$file" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	p=$P; c=$C; s=$S; case $file in $P) p=$out/f.sv;; $C) c=$out/f.sv;; $S) s=$out/f.sv;; esac
	if one "$p" "$c" "$s" "-P sms_clksw_tb.SWITCHES=45 -P sms_clksw_tb.DS1=600000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL\|^CHIP\|^READ' "$out/log"; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$out/log" | cut -c1-120)"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
no_park|de25/rtl/pll.sv|s/ST_PARK: if (s_park\[1\])/ST_PARK: if (1'b1)/;s/begin hold <= 1'b1; st/begin st/
no_wait|de25/rtl/pll.sv|s/ST_SEL:  if (\&cnt)/ST_SEL:  if (1'b1)/;s/ST_RUN:  if (running)/ST_RUN:  if (1'b1)/;s/sel <= want; cnt/hold <= 1'b0; sel <= want; cnt/
count_runs_on|de25/rtl/sms_ce.sv|s/if (!hs\[1\]) begin/if (1'b1) begin/
park_at_once|rtl/sdram.sv|s/parked <= .*;/parked <= 1'b1;/
never_moves|de25/rtl/pll.sv|s/sel <= want; //
lock_drops|de25/rtl/pll.sv|s/locked <= sel ? s_ntsc\[1\] : s_pal\[1\]/locked <= ~hold \& s_pal[1]/
F
[ $fail = 0 ] && echo "PASSED: sms_clksw, $n runs, $f planted faults caught" || { echo "FAILED: sms_clksw"; exit 1; }
