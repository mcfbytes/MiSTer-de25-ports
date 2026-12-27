#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model (tb/de25/sdram_v21_tb.sv), with the numbers of each core that has v2.1's text,
# two spreads of assumed board delays, planted faults, and upstream's own text, which must fail at 16 MHz and at 96 MHz.
# usage: tb/de25/sdram_v21.sh [elk|bk|fm7|coco2|all|sweep NAME]   (default elk; BK0011M is bk)
# env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), V21_BASE (upstream's rtl/sdram.sv, default rtl/sdram.sv)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sdram_v21.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
DUT=de25/rtl/sdram_a5.sv
set_of() { # the core's clock (ps), phase, REFRESH, WR_IDLE, EARLY and how it asks; SPAN: the phases a sweep tries
	case $1 in
		elk)   S="T=62500 P=31250 REFRESH=58 WR_IDLE=2 EARLY=1"; SPAN="6000 10000 15000 20000 25000 31250 37000 42000 47000 52000 57000 62000";;
		bk)    S="T=10416 P=5208 REFRESH=360 WR_IDLE=4 EARLY=0 PACE=40 TAKE=23"; SPAN="2000 3000 3600 4200 4700 5208 5700 6200 6700 7200 8000 9000";;
		fm7)   S="T=20834 P=16500 REFRESH=180 WR_IDLE=3 EARLY=0"; SPAN="8000 10417 12000 13000 14000 15000 16000 16500 17000 18000 19000 20000";;
		coco2) S="T=17460 P=13000 REFRESH=218 WR_IDLE=3 EARLY=0"; SPAN="7000 8730 10000 11000 12000 13000 14000 15000 16000 17000";;
		*) echo "sdram_v21.sh: no core $1" >&2; exit 2;;
	esac
}
one() { # NAME DUT PARAMETERS [iverilog options]
	a=; for x in $3; do a="$a -P sdram_v21_tb.$x"; done
	run "iverilog -g2012 ${4:-} -s sdram_v21_tb -o $out/$1.vvp $a tb/de25/sdram_v21_tb.sv tb/de25/sdram_v21_model.sv $2 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
fail=0; n=0
runs() {
	set_of "$1"
	for d in "DC=2300 DI=1200" "DC=4500 DI=2000"; do
		n=$((n + 1)); one r $DUT "$S SEED=$n $d" || fail=1
		grep '^PASS\|^FAIL\|CHIP\|error\|^  ' "$out/r.log" | head -12 | sed "s/^/$1: /"
	done
}
case ${1:-elk} in
	sweep)
		set_of "${2:-elk}"
		for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
			ok=
			for ph in $SPAN; do one s $DUT "$(echo "$S" | sed "s/ P=[0-9]*/ P=$ph/") N=300 $d" && ok="$ok $ph" || :; done
			echo "${2:-elk}, $d: phases that pass:${ok:- none}"
		done
		exit 0;;
	all) for c in elk bk fm7 coco2; do runs $c; done;;
	*) runs "${1:-elk}";;
esac
# upstream's text as Icarus takes it: the block's variables at module scope with their start values, no altddio_out, and
# SDRAM_DQ from a register. It must fail at 16 MHz on the capture and on the refresh, or the model is not strict.
python3 -I - "${V21_BASE:-rtl/sdram.sv}" "$out/ref.sv" <<'PY'
import sys
s = open(sys.argv[1], newline='').read().replace('\r', '')
def cut(a, b):
    global s
    i = s.index(a); j = s.index(b, i) + len(b); t = s[i:j]; s = s[:i] + s[j:]; return t
v = cut('\treg old_we, old_rd;\n', '\tstate_t state = STATE_STARTUP;\n')
i = s.index('\naltddio_out'); s = s[:i] + '\nendmodule\n'
def rep(a, b, n):
    global s
    assert s.count(a) == n, a; s = s.replace(a, b)
rep('module sdram\n', 'module sdram_v21_ref\n', 1)
rep('always @(posedge clk) begin\n', v + 'reg [15:0] dq_r = 16\'bZ;\nwire [15:0] dq_o = dq_r;\nwire dq_oe = dq_r !== 16\'bZ;\nassign SDRAM_DQ = dq_r;\nalways @(posedge clk) begin\n', 1)
rep('SDRAM_DQ <= ', 'dq_r <= ', 2)
rep('inout  reg [15:0] SDRAM_DQ', 'inout  wire [15:0] SDRAM_DQ', 1)
# `command` above its first use
c = '\nreg  [2:0] command;\n'
rep(c, '\n', 1); rep('assign SDRAM_CKE  = 1;\n', 'reg  [2:0] command;\nassign SDRAM_CKE  = 1;\n', 1)
open(sys.argv[2], 'w').write(s)
PY
set_of elk
for g in 7812500 0; do    # 0: the refresh is not judged, so the capture alone must fail
	[ $g = 0 ] && what="capture" || what="refresh and capture"
	sed "s/REF_GAP = 7812500/REF_GAP = $([ $g = 0 ] && echo 2000000000 || echo $g)/; s/initref < 8/initref < 2/" tb/de25/sdram_v21_model.sv > "$out/m.sv"
	a=; for x in $S; do a="$a -P sdram_v21_tb.$x"; done
	run "iverilog -g2012 -DV21_REF -s sdram_v21_tb -o $out/u.vvp $a -P sdram_v21_tb.N=500 tb/de25/sdram_v21_tb.sv $out/m.sv $out/ref.sv && vvp -n $out/u.vvp" > "$out/u.log" 2>&1 || :
	if grep -q '^PASS' "$out/u.log"; then echo "FAIL control: upstream's text passes at 16 MHz ($what)"; fail=1
	elif grep -q '^FAIL' "$out/u.log" && grep -q 'READ' "$out/u.log" && { [ $g = 0 ] || grep -q 'no refresh for too long' "$out/u.log"; }; then
		echo "ok   control, upstream's text at 16 MHz fails on $what: $(grep -m1 'READ' "$out/u.log")"
	else echo "FAIL control: upstream's text did not fail as expected ($what)"; tail -4 "$out/u.log"; fail=1; fi
done
# and with BK0011M's numbers (96 MHz): the start-up wait, WRITE to REFRESH, and the gap between refreshes
set_of bk
sed "s/errors <= 8/errors <= 400/" tb/de25/sdram_v21_model.sv > "$out/m.sv"; ! cmp -s tb/de25/sdram_v21_model.sv "$out/m.sv"
a=; for x in $S; do a="$a -P sdram_v21_tb.$x"; done
run "iverilog -g2012 -DV21_REF -s sdram_v21_tb -o $out/u.vvp $a -P sdram_v21_tb.N=500 tb/de25/sdram_v21_tb.sv $out/m.sv $out/ref.sv && vvp -n $out/u.vvp" > "$out/u.log" 2>&1 || :
for w in 'PRECHARGE inside the power-up wait' 'REFRESH with a bank open\|tRP to REFRESH\|tRC to REFRESH' 'no refresh for too long'; do
	if grep -q '^FAIL' "$out/u.log" && grep -q "CHIP .*\($w\)" "$out/u.log"; then echo "ok   control, upstream's text at 96 MHz: $(grep -m1 "CHIP .*\($w\)" "$out/u.log")"
	else echo "FAIL control: upstream's text at 96 MHz does not show: $w"; tail -4 "$out/u.log"; fail=1; fi
done
f=0
while IFS='|' read -r core name expr; do
	f=$((f + 1)); set_of "$core"; sed "$expr" $DUT > "$out/f$f.sv"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "$S N=3000"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f.log"; then echo "ok   fault $name ($core): $(grep -m1 'CHIP\|^  ' "$out/f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; fi
done <<'F'
elk|capture_as_v21|s/(EARLY == 0)/1'b1/;s/(EARLY != 0) ? data_ready_delay\[0\] : fresh/fresh/
elk|refresh_of_v21|s/refresh_forced      = {REFRESH, 1'b0}/refresh_forced      = 15'd1560/;s/> {1'b0, REFRESH}/> 15'd780/
elk|refresh_60|s/refresh_forced      = {REFRESH, 1'b0}/refresh_forced      = 15'd120/;s/> {1'b0, REFRESH}/> 15'd60/
elk|two_startup_refreshes|s/startup_refresh_max-15'd71, startup_refresh_max-15'd63, startup_refresh_max-15'd55, startup_refresh_max-15'd47,//;s/startup_refresh_max-15'd39, startup_refresh_max-15'd31, //
elk|short_startup|s/sdram_startup_cycles= 15'd20100/sdram_startup_cycles= 15'd1500/
elk|no_precharge_all|s/command     <= CMD_PRECHARGE;/command     <= CMD_NOP;/
elk|ready_too_early|s/ready   <= ~(new_rd | new_we);/ready   <= 1;/
elk|write_enable_late|s/dq_oe <= (state == STATE_OPEN_2) & save_we/dq_oe <= (state == STATE_IDLE_2)/
elk|no_auto_precharge|s/2'b10, save_addr/2'b00, save_addr/
elk|byte_masks_swapped|s/~new_wtbt\[1\] : ~save_addr\[0\]/~new_wtbt[1] : save_addr[0]/;s/~new_wtbt\[0\] :  save_addr\[0\]/~new_wtbt[0] : ~save_addr[0]/
elk|short_cut_after_write|s/if(!(ready & ~save_we & /if(!(ready \& /
bk|write_idle_2|s/STATE_IDLE + WR_IDLE/STATE_IDLE_2/
fm7|old_word|s/word = fresh ? dq_i : data/word = data/
F
[ $fail = 0 ] && echo "PASSED: sdram_v21, $n runs, $f planted faults caught" || { echo "FAILED: sdram_v21"; exit 1; }
