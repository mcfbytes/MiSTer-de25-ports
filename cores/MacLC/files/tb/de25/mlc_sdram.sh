#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v, as the DE25-Nano builds it, against a strict model of the board's chip under the core's own handshakes; then
# broken copies of it, each of which must trip the rule it breaks. Needs iverilog 12 or later.
# usage: bash tb/de25/mlc_sdram.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
w=${DE25_TB_OUT:-tb/out/de25}/mlc_sdram; mkdir -p "$w"
rc=0

run() { # file [parameters]
	f=$1; shift; P=""; for p in "$@"; do P="$P -Ptb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 $P -s tb -o "$w/a.out" tb/de25/mlc_sdram_tb.sv tb/de25/st_sdram_model.sv \
		sys/de25/de25_sdram_clk.sv "$f" 2> "$w/err" || { cat "$w/err"; return 1; }
	vvp -n "$w/a.out"
}
for l in 0 1; do
	run rtl/sdram.v LOCK=$l | tee "$w/log$l"
	grep -q '^PASS$' "$w/log$l" || { echo "mlc_sdram: FAIL (the faults were not tried: they prove nothing while the good file fails)"; exit 1; }
done
fault() { # name, sed expression, the counter that must not be 0
	sed -E "$2" rtl/sdram.v > "$w/f.v"
	cmp -s rtl/sdram.v "$w/f.v" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.v" LOCK=1 > "$w/flog" || true
	if grep -q '^FAIL' "$w/flog" && grep -qE "$3 [1-9]" "$w/flog"; then echo "fault $1: caught ($3)"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "one clock from ACTIVE"      "s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/"                    tRCD
fault "seven refreshes"            "s/reset >= 2 (..) reset <= 9/reset >= 3 \1 reset <= 9/"          short-start
fault "a re-start in an access"    "s/if \(init_s\[1\] && !seq_busy && !ref_busy\)/if (init_s[1])/"    dropped
fault "a late capture"             "s/^always @\(posedge clk_64\) sd_data_q <= sd_data_rd;/always @(negedge clk_64) sd_data_q <= sd_data_rd;/" wrong
fault "a late floppy word"         "s/seq == STATE_READ - 3'd1\) && !src_cpu && !src_eth && oe_latch\) dout/seq == STATE_READ) \&\& !src_cpu \&\& !src_eth \&\& oe_latch) dout/" wrong
fault "the data pins never driven" "s/^				dq_oe <= we_latch;/				dq_oe <= 1'b0;/"                  wrong
fault "a download that answers the CPU" "s/^(.*)dl_ack    <= 1;.*/\1dl_ack <= 1; cpu_done <= 1;/"       wrong
[ $rc = 0 ] && echo "mlc_sdram: PASS" || echo "mlc_sdram: FAIL"
exit $rc
