#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv against a strict chip model and in lockstep with the DE10's rtl/Mem/sdram.sv (vb_sdram_tb.sv): no
# timing violation, the same answers and commands in every clock, over the phases the board sweep covers. Then each
# planted fault must fail.
# usage: tb/de25/vb_sdram.sh [ACCESSES]   (default 60000)   needs iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-60000}
O=${DE25_TB_OUT:-tb/out/de25}/vb_sdram; mkdir -p "$O"
command -v iverilog >/dev/null || { echo "vb_sdram.sh: needs iverilog" >&2; exit 2; }
sed 's/^module sdram #(/module sdram_de10 #(/' rtl/Mem/sdram.sv > "$O/de10.sv"
grep -q '^module sdram_de10' "$O/de10.sv" || { echo "FAIL vb_sdram: the DE10 text's module line was not found"; exit 1; }
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pvb_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s vb_sdram_tb -o "$O/$n.vvp" tb/de25/vb_sdram_tb.sv tb/de25/vb_sdram_model.sv "$d" "$O/de10.sv" \
		sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL vb_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
for a in "s1 SEED=1" "s2 SEED=2" "p6 PH=6000" "p7 PH=7000" "p9 PH=9000" "p10 PH=10000"; do
	# shellcheck disable=SC2086
	set -- $a
	run "$1" de25/rtl/sdram_a5.sv N="$N" "$2"
	grep -v 'finish called' "$O/$1.log"
	grep -q '^PASS' "$O/$1.log" || fail=1
done
run base de25/rtl/sdram_a5.sv N=4000   # the faults' own length must pass without a fault
grep '^PASS\|^FAIL' "$O/base.log"; grep -q '^PASS' "$O/base.log" || fail=1
fault() {   # NAME WHAT SED
	sed -e "$3" de25/rtl/sdram_a5.sv > "$O/$1.sv"
	cmp -s de25/rtl/sdram_a5.sv "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=4000
	if ! grep -q '^FAIL: phase' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2) fails: $(grep -m1 -o "^FAIL.*" "$O/$1.log" | sed "s/.*accesses, //" | cut -c1-70)"; fi
}
fault rcd    "READ one clock after ACTIVE"         "s/W_RCD      = 5'd1/W_RCD      = 5'd0/"
fault gap    "the next command a clock early"      "s/W_GAP      = 5'd6/W_GAP      = 5'd5/"
fault rfc    "75 ns between start-up refreshes"    "s/W_RFC_INIT = 5'd6/W_RFC_INIT = 5'd5/"
fault initr  "two start-up refreshes"              "s/3'd7;       \/\/ start-up/3'd1;       \/\/ start-up/;s/init_ref_q <= 3'd7/init_ref_q <= 3'd1/"
fault cas    "data taken a clock early"            "s/W_CAS      = 5'd3/W_CAS      = 5'd2/"
fault oe     "write data without its enable"       's/dq_oe_q  <= .*/dq_oe_q  <= 1'"'"'b0;/'
fault bank   "READ and WRITE to bank 0"            "s/: active_ba_q;/: 2'd0;/"
fault mask   "byte enables ignored"                "s/active_we_q ? ~active_be_q : 2'b00/2'b00/"
fault debt   "two of three refresh pulses forgotten" "s/refresh_debt_q != 3'd7/refresh_debt_q == 3'd0/"
[ $fail = 0 ] && echo "PASSED: vb_sdram" || { echo "FAILED: vb_sdram"; exit 1; }
