#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The cartridge SDRAM path (ngp_cart_sdram, cart_sdram, sdram) in its DE25 form against a strict chip model, beside its
# DE10 text on the same requests (ngpc_sdram_tb.sv), then planted faults that must each fail, each with a FAIL line of the bench or the chip.
# usage: tb/de25/ngpc_sdram.sh [ACCESSES]   (default 20000)   needs iverilog; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=$(mktemp -d "${TMPDIR:-/tmp}/ngpc_sdram.XXXXXX"); trap 'rm -rf "$O"' EXIT
F="rtl/Mem/sdram.sv rtl/Mem/cart_sdram.sv rtl/cart/ngp_cart_sdram.sv"
# shellcheck disable=SC2086
iverilog -E -g2012 -DMISTER_DE25 -DSYNTHESIS -o "$O/de25.sv" $F
# without SYNTHESIS the DE10 text has its own model of the DDIO cells
# shellcheck disable=SC2086
iverilog -E -g2012 -o "$O/de10.p" $F
sed -E 's/\b(ngp_cart_sdram|cart_sdram)\b/\1_de10/; s/^module sdram /module sdram_de10 /; s/^([[:space:]]*)sdram #\(/\1sdram_de10 #(/' "$O/de10.p" > "$O/de10.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pngpc_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s ngpc_sdram_tb -o "$O/$n.vvp" tb/de25/ngpc_sdram_tb.sv tb/de25/ngpc_sdram_model.sv "$d" "$O/de10.sv" \
		sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL ngpc_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
for x in 3000 5000 7000; do
	run "x$x" "$O/de25.sv" N="$N" SEED="$x" XRET="$x"
	cat "$O/x$x.log"
	grep -q '^PASS' "$O/x$x.log" || fail=1
done
run base "$O/de25.sv" N=2000     # the faults' own run length, no fault
if grep -q '^PASS' "$O/base.log"; then echo "ok   the faults' run length passes without a fault"; else echo "FAIL base"; cat "$O/base.log"; fail=1; fi
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=2000
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -m1 '^FAIL' "$O/$1.log")"; fi
}
fault trfc "tRFC 63 ns, the DE10's"               "s/T_RFC_NS = 32'd80/T_RFC_NS = 32'd63/"
fault tras "a READ 3 clocks after ACTIVE"         "s/T_READ_RCD_AGE = 16'd3/T_READ_RCD_AGE = 16'd2/"
fault rcd  "a WRITE 1 clock after ACTIVE"         "s/(T_RCD_NS = [^;]*)32'd18 : 32'd21;/\132'd10 : 32'd10;/"
fault rp   "ACTIVE or REFRESH 1 clock after PRECHARGE" "s/(T_RP_NS = [^;]*)32'd18 : 32'd21;/\132'd10 : 32'd10;/"
fault late "data taken a clock early"             "s/DQ_CAPTURE_PIPELINE = 16'd3/DQ_CAPTURE_PIPELINE = 16'd2/"
fault dq   "write data 4 ns late"                 "s/dq_oe_q <= \(\(state_q/dq_oe_q <= #4ns ((state_q/"
fault oe   "DQ driven a clock early"              "s/\(wait_q == 16'd0\) \&\& active_we_q/(wait_q == 16'd1) \&\& active_we_q/"
fault refi "refresh every 15.6 us"                "s/32'd7_800/32'd15_600/"
fault ref  "no refresh"                           "s/refresh_pending = refresh_debt_with_add != 5'd0/refresh_pending = 1'b0/"
[ $fail = 0 ] && echo "ngpc_sdram: PASS" || { echo "ngpc_sdram: FAIL"; exit 1; }
