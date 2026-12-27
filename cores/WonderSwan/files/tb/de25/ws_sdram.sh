#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv, as the DE25-Nano builds it, against a strict model of the board's chips under the core's traffic; then
# broken copies of it, each of which must trip the rule it breaks. Needs iverilog 12 (or DE25_TB_IMAGE, an image that has it).
set -eu
cd "$(dirname "$0")/../.."
if [ -z "${DE25_TB_INNER:-}" ] && ! iverilog -V 2>/dev/null | grep -q 'version 12'; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "ws_sdram.sh: needs Icarus Verilog 12, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/ws_sdram.sh
fi
w=${TMPDIR:-/tmp}/ws_sdram.$$; mkdir -p "$w"; trap 'rm -rf "$w"' EXIT
rc=0

run() { # file
	iverilog -g2012 -DMISTER_DE25 -s tb -o "$w/a.out" tb/de25/ws_sdram_tb.sv tb/de25/ws_sdram_model.sv "$1" 2>"$w/err" || { cat "$w/err"; return 1; }
	vvp -n "$w/a.out"
}

run rtl/sdram.sv | tee "$w/log"
grep -q '^PASS$' "$w/log" || { echo "ws_sdram: FAIL (the faults were not tried: they prove nothing while the good file fails)"; exit 1; }

fault() { # name, sed expression, the counter that must not be 0
	sed -E "$2" rtl/sdram.sv > "$w/f.sv"
	cmp -s rtl/sdram.sv "$w/f.sv" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.sv" > "$w/log" || true
	if grep -q '^FAIL$' "$w/log" && grep -qE "$3 [1-9]" "$w/log"; then echo "fault $1: caught ($3)"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "one clock from ACTIVE"         's/state      <= STATE_WAIT;/state <= STATE_RW1;/'                  tRCD
fault "precharge a clock early"       's/state +<= STATE_PRE0;/state <= STATE_PRE;/'                      tWR
fault "one clock after the precharge" 's/state       <= STATE_IDLE_2;/state <= STATE_IDLE;/'              REF-with-open-bank
fault "auto precharge as well"        's/SDRAM_A\[10\] <= 0; +\/\/ no auto.*$//'                          auto-precharge
fault "short refresh"                 's/state    <= STATE_IDLE_7;/state <= STATE_IDLE_5;/'               tRFC
fault "the right word, but late"      's/(ch3_dout\[15:00\] <=) dq_reg;/\1 #30000 dq_reg;/'               'wrong or late'
fault "own refresh in play"           "s/cycles_per_refresh  = 14'd830/cycles_per_refresh  = 14'd400/"    'own in play'
fault "start-up refreshes too close"  's/-196\+10\*i/-196+8*i/; s/-96\+10\*i/-96+8*i/'                    tRFC
[ $rc = 0 ] && echo "ws_sdram: pass" || echo "ws_sdram: FAIL"
exit $rc
