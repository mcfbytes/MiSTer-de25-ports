#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv's DE25 text on a strict chip model, in lockstep with upstream's (tb/de25/sms_sdram_tb.sv): both rates,
# both slot lengths, two sets of board delays, planted faults. `sweep` prints the phases that work.
# usage: tb/de25/sms_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), SMS_BASE
set -eu
cd "$(dirname "$0")/../.."
BASE=${SMS_BASE:-bb77fbd}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sms_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
# upstream's controller for Icarus: another module name, SDRAM_DQ through a register and a wire, STATE_CONT at 4 bits
git show "$BASE:rtl/sdram.sv" | sed -e 's/^module sdram$/module sdram_de10/' -e 's/inout  reg \[15:0\] SDRAM_DQ/inout  wire [15:0] SDRAM_DQ/' \
	-e 's/^\(\s*\)SDRAM_DQ <= 16/\1dq_r <= 16/' -e 's/if(q == STATE_CONT) SDRAM_DQ <=/if(q == STATE_CONT) dq_r <=/' \
	-e 's/^localparam STATE_CONT /localparam [3:0] STATE_CONT /' -e 's/^reg  \[3:0\] q;/reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\nreg  [3:0] q = 0;/' > "$out/ref.sv"
grep -q 'module sdram_de10' "$out/ref.sv" && [ "$(grep -c dq_r "$out/ref.sv")" = 3 ] || { echo "FAIL: upstream's sdram.sv is not what the edits expect"; exit 1; }
one() { # NAME DUT PARAMETERS
	run "iverilog -g2012 -DMISTER_DE25=1 -s sms_sdram_tb -o $out/$1.vvp $3 tb/de25/sms_sdram_tb.sv tb/de25/sms_sdram_model.sv de25/rtl/sms_ce.sv $2 $out/ref.sv && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
p() { a=; for x in $1; do a="$a -P sms_sdram_tb.$x"; done; echo "$a"; }
if [ "${1:-}" = sweep ]; then
	for t in 18624 18796; do for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 8000 9312 10000 11000 12000 13000 13500 14000 14500 15000 15500 16000 17000 18000; do
			one sw rtl/sdram.sv "$(p "T=$t P=$ph SLOT10=1 N=300 NDL=200 $d")" && ok="$ok $ph" || :
		done
		echo "T $t, $d: phases that pass:${ok:- none}"
	done; done
	exit 0
fi
phase() { grep -o '@[0-9]*ps' "$1" | tr -dc 0-9; }
PP=$(phase de25/core_up); PN=$(phase de25/vid_mhz); fail=0; n=0
for s in 0 1; do for g in 1 8; do for d in "DC=2300 DI=1200" "DC=4500 DI=2000"; do for tp in "18624 $PN" "18796 $PP"; do
	set -- $tp; n=$((n + 1))
	one r rtl/sdram.sv "$(p "T=$1 P=$2 SLOT10=$s GAP=$g SEED=$n $d")" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -12
done; done; done; done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" rtl/sdram.sv > "$out/f$f.sv"
	if cmp -s rtl/sdram.sv "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "$(p "T=18624 P=$PN GAP=1 N=500")"; then echo "FAIL fault $name: not caught"; fail=1
	else grep -q '^FAIL\|CHIP' "$out/f.log" && echo "ok   fault $name: $(grep -m1 'CHIP\|READ\|LOCKSTEP\|acked\|^FAIL' "$out/f.log")" || { echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; }; fi
done <<'F'
trcd_1|s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/
capture_early|s/^localparam STATE_READY = STATE_CONT+CAS_LATENCY+1/localparam STATE_READY = STATE_CONT+CAS_LATENCY/
no_forced_refresh|s/wire       ref_due = &ref_cnt/wire       ref_due = 1'b0/
no_init_refresh|s/init_ref <= (reset <= 12/init_ref <= (reset > 31/
no_init_wait|s/else if(init_wait != 0)/else if(1'b0)/
accept_in_init|s/if(mode == MODE_NORMAL) begin$/if(1'b1) begin/
write_enable_late|s/dq_oe  <= (q == STATE_CONT)/dq_oe  <= (q == STATE_CONT+1)/
no_auto_precharge|s/a\[0\] \& wr, 2'b10/a[0] \& wr, 2'b00/
old_word|s/wire \[15:0\] sd_now = dq_new ? dq_i : sd_dat/wire [15:0] sd_now = sd_dat/
F
[ $fail = 0 ] && echo "PASSED: sms_sdram, $n runs, $f planted faults caught" || { echo "FAILED: sms_sdram"; exit 1; }
