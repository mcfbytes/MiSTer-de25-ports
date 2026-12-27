#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v, as the DE25-Nano builds it, against a strict model of the board's chip under the core's own frames, with both
# readings of the auto precharge (LOCK) and at the ends of the phase window; then broken copies of it, each of which must
# trip the rule it breaks. The arms run at once. Needs iverilog 12 or later.
# usage: bash tb/de25/st_sdram.sh [N]   (N random frames an arm, default 60000)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-60000}; w=${DE25_TB_OUT:-tb/out/de25}/st_sdram; mkdir -p "$w"
rc=0

run() { # log name, file [parameters]
	l=$1 f=$2; shift 2; P=""; for p in "$@"; do P="$P -Ptb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 -Ptb.N=$N $P -s tb -o "$w/$l.vvp" tb/de25/st_sdram_tb.sv tb/de25/st_sdram_model.sv \
		sys/de25/de25_sdram_clk.sv "$f" > "$w/$l.log" 2>&1 && vvp -n "$w/$l.vvp" > "$w/$l.log" 2>&1 || echo "did not run" >> "$w/$l.log"
}
# the model has 1 ns from the FPGA to the chip and 3 ns back: a round trip of 4 ns (de25/NOTES.md, "Capture phase")
run lock0 rtl/sdram.v LOCK=0 & run lock1 rtl/sdram.v LOCK=1 & run late rtl/sdram.v LOCK=1 PH=6500 &
run ph_low rtl/sdram.v LOCK=1 PH=1500 & run ph_high rtl/sdram.v LOCK=1 PH=9800 & wait
for l in lock0 lock1 late; do
	grep -v 'finish called' "$w/$l.log" | sed "s/^/$l: /"
	grep -q '^PASS$' "$w/$l.log" || { echo "st_sdram: FAIL $l (the faults were not tried: they prove nothing while the good file fails)"; exit 1; }
done
for l in ph_low ph_high; do # far outside the window: the bench must say so
	if grep -q '^FAIL$' "$w/$l.log"; then echo "ok   phase $l: seen ($(grep '^frames' "$w/$l.log"))"; else echo "phase $l: MISSED"; rc=1; fi; done
fault() { # name, sed expression, the counter that must not be 0
	sed -E "$2" rtl/sdram.v > "$w/f_$1.v"
	cmp -s rtl/sdram.v "$w/f_$1.v" && { echo "fault $1: the edit found nothing"; return 1; }
	run "f_$1" "$w/f_$1.v" LOCK=1
	if grep -q '^FAIL$' "$w/f_$1.log" && grep -qE "$3 [1-9]" "$w/f_$1.log"; then echo "ok   fault $1: caught ($3)"; else echo "fault $1: MISSED"; return 1; fi
}
P=""
fault one_clock_from_ACTIVE "s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/"            tRCD & P="$P $!"
fault seven_refreshes       "s/reset >= 2 (..) reset <= 9/reset >= 3 \1 reset <= 9/"  short-start & P="$P $!"
fault a_ROM_slot_writes     "s/we_q <= we . ~rom_port;/we_q <= we;/"                   wrong & P="$P $!"
fault a_late_word           "s/STATE_CMD_CONT \+ CAS_LATENCY \+ 2'd2/STATE_CMD_CONT + CAS_LATENCY + 2'd3/" wrong & P="$P $!"
fault pins_never_leave      "s/^	dq_oe <= 1'b0;/	dq_oe <= dq_oe;/"                    wrong & P="$P $!"
fault write_as_upstream     "s/t == STATE_CMD_CONT \+ 1'd1 \&\& we_q/t == STATE_CMD_CONT \&\& we/" tRAS & P="$P $!"
for p in $P; do wait "$p" || rc=1; done
[ $rc = 0 ] && echo "st_sdram: PASS" || echo "st_sdram: FAIL"
exit $rc
