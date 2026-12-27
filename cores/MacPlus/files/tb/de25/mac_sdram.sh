#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict model of the board's chip in the core's own frames; then broken copies of it, each
# of which must trip what it breaks. With `sweep`, the simulated window of SDRAM_CLK's phase. Needs iverilog 12 or later.
# usage: bash tb/de25/mac_sdram.sh [sweep]   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
w=${DE25_TB_OUT:-tb/out/de25}/mac_sdram; mkdir -p "$w"
src=de25/rtl/sdram_a5.sv
rc=0

run() { # file [parameters]
	f=$1; shift; P=""; for p in "$@"; do P="$P -Ptb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 $P -s tb -o "$w/a.out" tb/de25/mac_sdram_tb.sv tb/de25/mac_sdram_model.sv \
		sys/de25/de25_sdram_clk.sv "$f" 2> "$w/err" || { cat "$w/err"; return 1; }
	vvp -n "$w/a.out"
}
if [ "${1:-}" = sweep ]; then
	for ph in $(seq 6000 500 15500); do echo "$ph ps: $(run $src PH="$ph" | grep -E '^(reads|PASS|FAIL)' | tr '\n' ' ')"; done
	exit 0
fi
for l in 0 1; do
	run $src LOCK=$l | tee "$w/log$l"
	grep -q '^PASS$' "$w/log$l" || { echo "mac_sdram: FAIL (the faults were not tried)"; exit 1; }
done
fault() { # name, sed expression, the counter that must not be 0
	sed -E "$2" $src > "$w/f.sv"
	cmp -s $src "$w/f.sv" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.sv" LOCK=1 > "$w/flog" || true
	if grep -q '^FAIL$' "$w/flog" && grep -qE "$3 [1-9]" "$w/flog"; then echo "fault $1: caught ($3)"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "one clock from ACTIVE"     "s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/"           tRCD
fault "seven refreshes"           "s/reset >= 2 && reset <= 9/reset >= 3 \&\& reset <= 9/"   short-start
fault "a word one clock late"     "s/t == STATE_READ \+ 3'd1/t == STATE_READ + 3'd3/"        wrong
fault "a word one clock early"    "s/t == STATE_READ \+ 3'd1/t == STATE_READ/"               wrong
fault "the strobes ignored"       "s/we_latch \? ~ds : 2'b00/2'b00/"                         wrong
fault "the data pins never leave" "s/^	dq_oe  <= 1'b0;/	dq_oe  <= dq_oe;/; s/dq_oe  <= we_latch;/dq_oe  <= dq_oe | we_latch;/" both-drive
[ $rc = 0 ] && echo "mac_sdram: PASS" || echo "mac_sdram: FAIL"
exit $rc
