#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form against a strict chip model, beside its DE10 text (mcr_sdram_tb.sv); sweeps of the SDRAM
# clock's and the capture clock's phase at five sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/mcr_sdram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/sdram.sv
sed -E 's/^module sdram\b/module sdram_de10/' "$O/de10.p" > "$O/de10.sv"
# Icarus takes no altddio_out, no inout reg and no name above its declaration: the DE10 copy is rewritten for them.
# Its clock is the bench's
python3 -I - "$O/de10.sv" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
def sub(pat, new, n=1):
    global t
    t, k = re.subn(pat, new, t, flags=re.S)
    assert k == n, (pat, k)
sub(r'altddio_out\s*#\(.*?sdramclk_ddr\s*\(.*?\);', '')
sub(r'inout\s+reg \[15:0\] SDRAM_DQ', 'inout [15:0] SDRAM_DQ')
sub(r'reg\s+\[2:0\] command;', '')
sub(r'assign SDRAM_nCS\b', "reg [2:0] command;\nreg [15:0] dq10r = 16'bz;\nassign SDRAM_DQ = dq10r;\nassign SDRAM_nCS")
sub(r'SDRAM_DQ <=', 'dq10r <=', 2)
open(sys.argv[1], 'w').write(t)
PY
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pmcr_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s mcr_sdram_tb -o "$O/$n.vvp" tb/de25/mcr_sdram_model.sv "$d" "$O/de10.sv" sys/de25/de25_sdram_clk.sv \
		tb/de25/mcr_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL mcr_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps [^@]*@.*/\1/p' de25/core_mhz); CP=$(sed -n 's/.*@\([0-9]*\)ps$/\1/p' de25/core_mhz)
# pad delays: the clock pin (DC), the commands (CO), clock out + data in (R). Two guesses, fast and slow; two from the first MCR2
# fit's report, fast and slow; the second fit's slow corner with the data 1.5 ns later than tAC (de25/NOTES.md)
i=0
for r in 0:0:200 0:1100:4400 1700:900:0 4900:2200:0 4400:2200:1500; do
	i=$((i + 1)); IFS=: read -r a b e <<-X
	$r
	X
	set -- "$a" "$b" "$e"
	for h in 0 1; do
		run "r$i-h$h" "$O/de25.sv" PH="$PH" CP="$CP" DC="$1" CO="$2" R="$3" HIRES=$h
		echo "phases $PH and $CP ps, delays $r, $([ $h = 1 ] && echo 20 || echo 10) MHz pixels: $(tail -2 "$O/r$i-h$h.log" | tr '\n' ' ')"
		grep -q '^PASS' "$O/r$i-h$h.log" || fail=1
	done
	for s in chip capture; do
		w=; k=0
		for ph in $(seq 0 12); do
			if [ $s = chip ]; then p="PH=$((ph * 1000)) CP=$CP"; else p="PH=$PH CP=$((ph * 1000))"; fi
			# shellcheck disable=SC2086
			run sw "$O/de25.sv" $p DC="$1" CO="$2" R="$3" PIX=300
			if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; k=$((k + 1)); fi
		done
		echo "sweep of the $s clock, delays $r, phases that pass (ns):$w"
		for m in -200 200; do                                  # the build's phase with 0.2 ns to spare on both sides
			if [ $s = chip ]; then p="PH=$((PH + m)) CP=$CP"; else p="PH=$PH CP=$((CP + m))"; fi
			# shellcheck disable=SC2086
			run sw "$O/de25.sv" $p DC="$1" CO="$2" R="$3" PIX=300
			grep -q '^PASS' "$O/sw.log" || { echo "FAIL mcr_sdram: the $s clock $m ps from the build's phase"; fail=1; }
		done
		[ $k -lt 13 ] || { echo "FAIL mcr_sdram: the sweep has no edge"; fail=1; }
	done
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" PH="$PH" CP="$CP" PIX=600
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL|reads)' "$O/$1.log" | cut -c1-90)"; fi
}
fault bank  "upstream's address map: one bank"       "s/\{2'b00, 2'b10, ch1_addr\[3:2\], ch1_addr\[24:4\], ch1_addr\[1\]\}/{2'b00, 2'b10, ch1_addr[24:1]}/"
fault early "upstream's start-up wait"               "s/14'd16200/14'd12100/"
fault refs  "two refreshes at the start"             "s/startup_refresh_max-71 &&/startup_refresh_max-23 \&\&/"
fault edge  "the pads sampled on the controller's clock" "s/always @\(posedge CLK_CAP\) dq_cap/always @(posedge clk) dq_cap/"
fault cl    "CL3 in the mode register"               "s/CAS_LATENCY *= 3'd2;/CAS_LATENCY = 3'd3;/"
fault ap    "no auto precharge"                      "s/\{2'b00, 2'b10, ch1_addr\[3:2\]/{2'b00, 2'b00, ch1_addr[3:2]/"
fault oe    "the data bus never released"            "s/^([[:space:]]*)dq_oe <= 0;/\1;/"
[ $fail = 0 ] && echo "mcr_sdram: PASS" || { echo "mcr_sdram: FAIL"; exit 1; }
