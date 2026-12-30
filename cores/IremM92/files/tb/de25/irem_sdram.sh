#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form against a strict chip model, beside its DE10 text (irem_sdram_tb.sv); a sweep of the SDRAM
# clock's phase at two sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/irem_sdram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irem_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/sdram.sv
sed -E 's/^module sdram\b/module sdram_de10/' "$O/de10.p" > "$O/de10.sv"
# Icarus takes no altddio_out, no inout reg and no name above its declaration: the DE10 copy is rewritten for them
python3 -I - "$O/de10.sv" <<'PY'
import re, sys
t = open(sys.argv[1]).read().replace('\r', '')
def sub(pat, new, n=1):
    global t
    t, k = re.subn(pat, new, t, flags=re.S)
    assert k == n, (pat, k)
sub(r'altddio_out\s*#\(.*?sdramclk_ddr\s*\(.*?\);', '')
sub(r'inout\s+reg \[15:0\] SDRAM_DQ', 'inout [15:0] SDRAM_DQ')
sub(r'reg\s+\[2:0\] command;\s*', '')
sub(r'reg\s+chip;\s*', '')
sub(r'assign SDRAM_nCS\b', "reg [2:0] command;\nreg chip;\nreg [15:0] dq10r;\nreg dq10_oe = 0;\nassign SDRAM_DQ = dq10_oe ? dq10r : 16'bz;\nassign SDRAM_nCS")
sub(r"SDRAM_DQ <= 16'bZ;", 'dq10_oe <= 0;')
sub(r'SDRAM_DQ <= saved_data;', 'begin dq10r <= saved_data; dq10_oe <= 1; end')
open(sys.argv[1], 'w').write(t)
PY
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pirem_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s irem_sdram_tb -o "$O/$n.vvp" tb/de25/irem_sdram_model.sv "$d" "$O/de10.sv" sys/de25/de25_sdram_clk.sv \
		tb/de25/irem_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL irem_sdram: $n does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
# pad delays R:CO:DC, ps: clock out + data in, the pins behind the clock pin, the clock pin behind the pins. Fits of eleven ports
# on this board give 1.6 to 4.3 ns, 0.9 ns and an estimated 1.4 ns (de25/NOTES.md); the 0.2 ns arm is only swept
for r in 200:0:0 1600:0:0 4300:1100:0 1600:0:1400 4300:0:1400; do
	IFS=: read -r rr co dc <<EOT
$r
EOT
	if [ "$rr" != 200 ]; then
		run full "$O/de25.sv" PH="$PH" R="$rr" CO="$co" DC="$dc"
		echo "phase $PH ps, delays $r:"; tail -8 "$O/full.log" | grep -v finish
		grep -q '^PASS' "$O/full.log" || fail=1
	fi
	w=
	for ph in $(seq 2 16); do
		run sw "$O/de25.sv" PH=$((ph * 500)) R="$rr" CO="$co" DC="$dc" N=100
		if grep -q '^PASS' "$O/sw.log"; then w="$w $((ph * 500))"; fi
	done
	echo "sweep, delays $r, phases that pass (ps, steps of 500):$w"
	case "$w " in *" 1000 "*) echo "FAIL irem_sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
# the control: the faults run with these parameters, so the unchanged text must pass with them
run control "$O/de25.sv" PH="$PH" N=600
grep -q '^PASS' "$O/control.log" || { echo "FAIL irem_sdram: the control of the faults does not pass"; fail=1; }
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" PH="$PH" N=600
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault trfc  "upstream's wait after a REFRESH"       "s/state +<= STATE_IDLE_8;/state <= STATE_IDLE_5;/"
fault trcd  "upstream's two clocks to the column"   "s/STATE_WAIT: +state <= STATE_WAIT2;/STATE_WAIT: state <= STATE_RW1;/"
fault trp   "upstream's wait after a read"          "s/state +<= STATE_IDLE_6;([^\n]*)$/state <= STATE_IDLE_5;/"
fault wr    "the write without its extra clock"     "s/saved_wr \? STATE_WR : STATE_RW1/STATE_RW1/"
fault ap    "no auto precharge"                     "s/\{2'b00, 1'b1, ch1_addr\[25:1\]\}/{2'b00, 1'b0, ch1_addr[25:1]}/"
fault cl    "CL2 in the mode register"              "s/CAS_LATENCY( *)= 3'd3;/CAS_LATENCY\1= 3'd2;/"
fault oe    "the data bus never released"           "s/^([[:space:]]*)dq_oe +<= dq_keep;.*/\1;/"
sed -E 's/dq_keep +<= 1;/;/' "$O/de25.sv" > "$O/keep.sv"; cmp -s "$O/de25.sv" "$O/keep.sv" && { echo "FAIL fault keep: changes nothing"; fail=1; }
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
for k in keep de25; do run "k_$k" "$O/$k.sv" PH=6433 R=1600 DC=1400 N=600; done
if grep -q '^CHIP released' "$O/k_keep.log" && ! grep -q '^CHIP released' "$O/k_de25.log"; then echo "ok   fault keep (the bus let go with the WRITE): seen"
else echo "FAIL fault keep was not seen"; fail=1; fi
[ $fail = 0 ] && echo "irem_sdram: PASS" || { echo "irem_sdram: FAIL"; exit 1; }
