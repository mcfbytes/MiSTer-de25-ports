#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v under MISTER_DE25 against a strict chip model (tb/de25/c64_sdram_tb.sv) at both TV systems' rates and phases
# and three board delays; then each planted fault must fail. `sweep` prints the phases that pass.
# usage: tb/de25/c64_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c64_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # CONTROLLER PARAMETERS
	a=; for x in $2; do a="$a -P c64_sdram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -s c64_sdram_tb -o $out/v $a tb/de25/c64_sdram_tb.sv tb/de25/c64_sdram_model.sv $1 && vvp -n $out/v" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
phase() { grep -o '@[0-9]*ps' "$1" | tr -dc 0-9; }
PAL="T=15860 P=$(phase de25/core_mhz)"; NTSC="T=15278 P=$(phase de25/vid_mhz)"
if [ "${1:-}" = sweep ]; then
	for t in 15860 15278; do for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 4000 6000 7500 8500 9500 10500 11500 12500 13500 14500; do one rtl/sdram.v "T=$t P=$ph SLOTS=2000 $d" && ok="$ok $ph" || :; done
		echo "T $t $d: phases that pass:${ok:- none}"
	done; done
	exit 0
fi
fail=0; n=0
for t in "$PAL" "$NTSC"; do for d in "" "DC=2300 DI=1200" "DC=4500 DI=2000"; do
	n=$((n + 1)); one rtl/sdram.v "$t SEED=$n $d" || fail=1
	grep -v 'finish\|warning' "$out/log" | tail -8
done; done
one rtl/sdram.v "$PAL SLOTS=4000" || { echo "FAIL base: the unfaulted design does not pass at the faults' setting"; fail=1; }
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" rtl/sdram.v > "$out/f.v"
	if cmp -s rtl/sdram.v "$out/f.v"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$out/f.v" "$PAL SLOTS=4000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^CHIP\|^BENCH' "$out/log"; then echo "ok   fault $name: $(grep -m1 '^CHIP\|^BENCH' "$out/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
trcd_1_clock|s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/
short_start|s/12'd1800/12'd100/
five_refreshes|s/reset >= 2 /reset >= 5 /
bank_dropped|s/sd_ba   <= ba_l;/sd_ba   <= 2'd0;/
wrong_byte|s/bt ? dout_r\[15:8\]/~bt ? dout_r[15:8]/
late_sample|s/dq_new  <= (q == STATE_READ)/dq_new  <= (q == STATE_READ + 1'd1)/
power_up_command|s/sd_cmd = CMD_NOP;/sd_cmd = 3'b000;/
no_refresh|s/if(refresh \&\& !last_refresh/if(1'b0 \&\& !last_refresh/
F
[ $fail = 0 ] && echo "PASSED: c64_sdram, $n runs, $f planted faults caught" || { echo "FAILED: c64_sdram"; exit 1; }
