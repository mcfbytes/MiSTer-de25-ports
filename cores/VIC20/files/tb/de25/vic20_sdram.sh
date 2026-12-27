#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv's DE25 text against a strict chip model, beside upstream's text (tb/de25/vic20_sdram_tb.sv): both TV
# modes at the phase built (de25/core_mhz, de25/vid_mhz) over two spreads of assumed board delays. `sweep` prints the
# phases that work. Planted faults must each fail. Status: see de25/NOTES.md, "Checks".
# usage: tb/de25/vic20_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), VIC20_BASE, VIC20_UP
set -eu
cd "$(dirname "$0")/../.."
BASE=${VIC20_BASE:-4386b36}
# upstream's text: from git, or from the directory VIC20_UP (`git archive` of the base) where there is no history
up() { if [ -n "${VIC20_UP:-}" ]; then cat "$VIC20_UP/$1"; else git show "$BASE:$1"; fi; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/vic20_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
# upstream's text, renamed, with a value for the two registers it leaves unset, a separate register behind its
# `inout reg` pins and its clock pin's register (altddio_out) taken out: iverilog reads neither. It also takes
# an unsized localparam as 32 bits in a casex item, where Quartus takes the 3 bits of its value
up rtl/sdram.sv | tr -d '\r' | sed -e 's/^module sdram$/module sdram_de10/' -e 's/^reg  \[2:0\] q;/reg  [2:0] q = 0; reg [15:0] dq_r; assign SDRAM_DQ = dq_r;/' \
	-e 's/^reg \[1:0\] mode;/reg [1:0] mode = 1;/' -e 's/inout  reg \[15:0\] SDRAM_DQ/inout [15:0] SDRAM_DQ/' -e "s/SDRAM_DQ <= 'Z/dq_r <= 16'hzzzz/" \
	-e 's/SDRAM_nWE, SDRAM_DQ} <=/SDRAM_nWE, dq_r} <=/' -e '/^altddio_out/,/^);/d' \
	-e 's/^localparam STATE_CONT /localparam [2:0] STATE_CONT /' > "$out/ref.sv"
[ "$(grep -c 'module sdram_de10\|dq_r;\|dq_r <=\|dq_r} <=\|mode = 1\|inout \[\|\[2:0\] STATE_CONT' "$out/ref.sv")" = 7 ] || { echo "FAIL: upstream's controller at $BASE is not what the edits expect"; exit 1; }
grep -q altddio "$out/ref.sv" && { echo "FAIL: altddio_out is still in the reference"; exit 1; }
one() { # NAME DUT PARAMETERS
	run "iverilog -g2012 -DMISTER_DE25=1 -s vic20_sdram_tb -o $out/$1.vvp $3 tb/de25/vic20_sdram_tb.sv tb/de25/vic20_sdram_model.sv $2 $out/ref.sv sys/de25/de25_sdram_clk.sv && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
p() { a=; for x in $1; do a="$a -P vic20_sdram_tb.$x"; done; echo "$a"; }
if [ "${1:-}" = sweep ]; then
	for t in 28194 30556; do for d in "DO=2500 DC=2300 DI=1200" "DO=3000 DC=3300 DI=1500" "DO=3500 DC=4500 DI=2000"; do
		ok=
		for ph in 0 2000 4000 6000 8000 9000 10000 11000 12000 13000 14000 15000 16000 18000 20000 22000 24000; do
			one sw rtl/sdram.sv "$(p "T=$t P=$ph N=300 NCUT=200 NDL=300 $d")" && ok="$ok $ph" || :
		done
		echo "T $t, $d: phases that pass:${ok:- none}"
	done; done
	exit 0
fi
phase() { grep -o '@[0-9]*ps' "$1" | tr -dc 0-9; }
PP=$(phase de25/core_mhz); PN=$(phase de25/vid_mhz); fail=0; n=0
for d in "DO=2500 DC=2300 DI=1200" "DO=3000 DC=3300 DI=1500"; do for tp in "28194 $PP" "30556 $PN"; do
	set -- $tp; n=$((n + 1))
	one r rtl/sdram.sv "$(p "T=$1 P=$2 SEED=$n $d")" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -12
done; done
# the faults' short setting must pass without a fault
one base rtl/sdram.sv "$(p "T=28194 P=$PP N=600 NCUT=600 NDL=600")" && echo "ok   no fault, short setting" || { echo "FAIL the short setting fails without a fault"; grep FAIL "$out/base.log"; fail=1; }
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" rtl/sdram.sv > "$out/f$f.sv"
	if cmp -s rtl/sdram.sv "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "$(p "T=28194 P=$PP N=600 NCUT=600 NDL=600")"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f.log"; then echo "ok   fault $name: $(grep -m1 'CHIP\|READ\|LOCKSTEP\|DOWNLOAD\|park\|^FAIL' "$out/f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; fi
done <<'F'
slot_cut|s/if(q != STATE_LAST) q <= q + 3'd1;/if(q != STATE_LAST \&\& !(~old_ref \& clkref)) q <= q + 3'd1;/
sampled_as_de10|s/data <= dq_i;/data <= SDRAM_DQ;/
one_init_refresh|s/reset <= 9 /reset <= 2 /
short_power_up|s/12'd1800/12'd100/
no_refresh|s/quiet ? CMD_NOP : CMD_AUTO_REFRESH/CMD_NOP/
write_data_late|s/dq_oe <= (q == STATE_CONT)/dq_oe <= (q == STATE_LAST)/
masks_swapped|s/assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A\[12:11\];/assign {SDRAM_DQML,SDRAM_DQMH} = SDRAM_A[12:11];/
parked_at_once|s/parked <= quiesce & (&still);/parked <= quiesce;/
refresh_while_stopped|s/quiet   <= quiesce;/quiet   <= 0;/
F
[ $fail = 0 ] && echo "PASSED: vic20_sdram, $n runs, $f planted faults caught" || { echo "FAILED: vic20_sdram"; exit 1; }
