#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The PAL/NTSC clock switch (de25/rtl/pll.sv, rtl/sdram.v, c128.sv's DDR hold and mem_on) under traffic and a
# download, over several PLL phases and with each selector moving later than the others; then each planted fault must fail.
# usage: tb/de25/c64_clksw.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c64_clksw.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # PLL SDRAM C64 PARAMETERS
	sed -n '/^reg \[1:0\] lock_s/,/^end/p' "$3" | tr -d '\r' > "$out/c64_text.vh"
	grep -q 'mem_on <= 0' "$out/c64_text.vh" || { echo "FAIL: no mem_on text in $3" > "$out/log"; return 1; }
	a=; for x in $4; do a="$a -P c64_clksw_tb.$x"; done
	run "iverilog -g2012 -I$out -DMISTER_DE25 -s c64_clksw_tb -o $out/v $a tb/de25/c64_clksw_tb.sv tb/de25/c64_sdram_model.sv tb/de25/c64_clk_models.sv $1 $2 && vvp -n $out/v" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
P=de25/rtl/pll.sv; S=rtl/sdram.v; C=c128.sv; fail=0; n=0
for v in "VID=0" "VID=1234" "VID=7777 DS1=300000" "VID=4400 DS0=300000" "VID=11003 DS2=300000" "VID=15001 DS0=19000 DS1=33000"; do
	n=$((n + 1)); one $P $S $C "$v SEED=$n" || fail=1
	grep -v 'finish\|warning' "$out/log" | tail -6
done
one $P $S $C "DS1=300000" || { echo "FAIL base: the unfaulted design does not pass at the faults' setting"; fail=1; }
f=0
while IFS='|' read -r name file expr; do
	f=$((f + 1)); sed "$expr" "$file" > "$out/f.sv"
	if cmp -s "$file" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	p=$P; s=$S; c=$C; case $file in "$P") p=$out/f.sv;; "$C") c=$out/f.sv;; *) s=$out/f.sv;; esac
	if one "$p" "$s" "$c" "DS1=300000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL VID\|^CHIP\|^READ\|^LOADER' "$out/log" || { [ "$name" = never_moves ] && grep -q '^FAIL timeout' "$out/log"; }; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$out/log" | cut -c1-120)"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
no_drain|de25/rtl/pll.sv|s/if (s_park\[1\] & s_idle\[1\])/if (1'b1)/;s/cnt == 7'd31/cnt == 7'd0/
no_ddr_wait|de25/rtl/pll.sv|s/s_park\[1\] & s_idle\[1\]/s_park[1]/
no_reset_hold|de25/rtl/pll.sv|s/rhold <= 1'b1; st/st/;s/if (s_park\[1\] & s_idle\[1\])/if (s_idle[1])/
no_mem_on_delay|c128.sv|s/else if (&mem_off) mem_on/else if (1'b1) mem_on/
never_moves|de25/rtl/pll.sv|s/sel <= tgt; //
F
[ $fail = 0 ] && echo "PASSED: c64_clksw, $n runs, $f planted faults caught" || { echo "FAILED: c64_clksw"; exit 1; }
