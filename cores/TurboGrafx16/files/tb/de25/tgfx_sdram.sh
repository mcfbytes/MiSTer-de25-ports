#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.v's DE25 form against a strict chip model and beside its DE10 text (tgfx_sdram_tb.sv): no timing violation,
# no wrong read, the same answers as the DE10 text on every clk_sys edge. Then each planted fault must fail.
# usage: tb/de25/tgfx_sdram.sh [CPU_CYCLES]   (default 60000)   needs iverilog; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
N=${1:-60000}
O=$(mktemp -d "${TMPDIR:-/tmp}/tgfx_sdram.XXXXXX"); trap 'rm -rf "$O"' EXIT
iverilog -E -DMISTER_DE25 -o "$O/de25.v" rtl/sdram.v
# the DE10 text in the form Icarus takes: an inout reg becomes a net and a register, STATE_CONT 4 bits (Icarus makes
# the unsized sum 5 bits wide inside the case items' concatenations)
iverilog -E -o "$O/de10.p" rtl/sdram.v
sed -e 's/^module sdram$/module sdram_de10/' -e 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
	-e 's/^assign SDRAM_nCS = 0;/reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\n&/' -e 's/SDRAM_DQ <= /dq_r <= /' \
	-e 's/^localparam STATE_CONT /localparam [3:0] STATE_CONT /' -e 's/SDRAM_nWE, SDRAM_DQ} <=/SDRAM_nWE, dq_r} <=/' "$O/de10.p" > "$O/de10.v"
[ "$(grep -c dq_r "$O/de10.v")" = 3 ] || { echo "FAIL tgfx_sdram: the DE10 text's SDRAM_DQ was not found as expected"; exit 1; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Ptgfx_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s tgfx_sdram_tb -o "$O/$n.vvp" tb/de25/tgfx_sdram_tb.sv tb/de25/tgfx_sdram_model.sv "$d" "$O/de10.v" \
		sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL tgfx_sdram: $n does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
for s in 1 2; do
	run "s$s" "$O/de25.v" N="$N" SEED=$s
	grep -v 'finish called\|^model .*: tR' "$O/s$s.log"
	grep -q '^PASS' "$O/s$s.log" || fail=1
done
fault() {   # NAME WHAT SED
	sed -e "$3" "$O/de25.v" > "$O/$1.v"
	cmp -s "$O/de25.v" "$O/$1.v" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.v" N=6000
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -m1 '^model DE25: violations\|^FAIL' "$O/$1.log")"; fi
}
fault ref3   "a REFRESH in the third round"          's/(round == 2) | first/first/'
fault first  "REFRESH after reset's end"             's/(round == 2) | first/(round == 2)/'
fault oe     "DQ driven a clock late"                's/(q == STATE_CONT);/(q == STATE_CONT+1);/'
fault rcd    "READ one clock after ACTIVE"           "s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/"
fault late   "data taken a clock early"              's/STATE_READY = STATE_CONT+CAS_LATENCY+2/STATE_READY = STATE_CONT+CAS_LATENCY+1/'
fault load   "no REFRESH due in a download"           's/~run \& (\&unref)/1'"'"'b0/'
fault norefresh "no REFRESH at all"                  's/no_ref ? CMD_NOP : CMD_AUTO_REFRESH/CMD_NOP/'
[ $fail = 0 ] && echo "tgfx_sdram: PASS" || { echo "tgfx_sdram: FAIL"; exit 1; }
