#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv in its DE25 form on a strict chip model (taito_sdram_tb.sv), beside its DE10 text; a sweep of the SDRAM
# clock's phase at two sets of pad delays; the DE10 text on the strict chip, which must fail; planted faults.
# usage: tb/de25/taitof2_sdram.sh [REQUESTS]   (default 3000 a channel)   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
N=${1:-3000}
O=${DE25_TB_OUT:-tb/out/de25}/taito_sdram
mkdir -p "$O"
W=${CH1W:-32}
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/sdram.sv
# the DE10 text for Icarus: the module renamed, `command` and `chip` declared first, the `inout reg` as a reg behind the pin
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
t = open(O + '/de10.p').read().replace('module sdram\n', 'module sdram_de10\n', 1)
t = re.sub(r'^reg  \[2:0\] command;\n|^reg        chip;\n', '', t, flags=re.M)
t = t.replace('inout  reg [15:0] SDRAM_DQ,', 'inout      [15:0] SDRAM_DQ,').replace('SDRAM_DQ <=', 'dq10 <=')
t = t.replace('assign SDRAM_nCS  = chip;', "reg [2:0] command;\nreg chip;\nreg [15:0] dq10;\nassign SDRAM_DQ = dq10;\n"
    "wire drive_now = dq10 !== 16'bz && command == 3'b100;\nassign SDRAM_nCS  = chip;")
open(O + '/de10.sv', 'w').write(t)
d = open(O + '/de25.sv').read()
d, n = re.subn(r'^assign SDRAM_DQ = dq_oe \? dq_out : .*$', r'\g<0>\nwire drive_now = dq_oe;', d, flags=re.M)
assert n == 1
open(O + '/de25.sv', 'w').write(d)
PYEOF
PH=$(sed -n 's/.*@\([0-9]*\)ps.*/\1/p' de25/core_up)
run() {   # NAME DUT STRICT_DE10 PARAMS...
	n=$1 d=$2 st=$3; shift 3; P=
	for p in "$@"; do P="$P -Ptaito_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -DCH1W="$W" -DDE10_STRICT="$st" -I tb/de25 -s taito_sdram_tb -o "$O/$n.vvp" tb/de25/taito_sdram_model.sv "$d" "$O/de10.sv" \
		sys/de25/de25_sdram_clk.sv tb/de25/taito_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
# pad delays R:SKEW:DC, ps: clock out + data in, the pins behind the clock pin, the clock pin behind the pins. Fits of eleven ports
# on this board give 1.6 to 4.3 ns, 0.9 ns and an estimated 1.4 ns (de25/NOTES.md, "Phase"); the 0.2 ns arm is only swept
for r in 200:0:0 1600:0:0 4300:1100:0 1600:0:1400 4300:0:1400; do
	IFS=: read -r rr sk dc <<EOT
$r
EOT
	if [ "$rr" != 200 ]; then
		run full "$O/de25.sv" 0 N="$N" SEED="$((rr + dc))" PH="$PH" R="$rr" SKEW="$sk" DC="$dc"
		cat "$O/full.log"; grep -q '^PASS' "$O/full.log" || fail=1
	fi
	w=
	for ph in $(seq 2 18); do
		run sw "$O/de25.sv" 0 N=200 PH=$((ph * 500)) R="$rr" SKEW="$sk" DC="$dc"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $((ph * 500))"; fi
	done
	echo "sweep, delays $r, phases that pass (ps, steps of 500):$w"
	case "$w " in *" 1000 "*) echo "FAIL sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
run ctl "$O/de25.sv" 1 N=600 PH="$PH" R=2000 SKEW=500
# the DE10 text's own commands against this chip: what the DE25 form changes
ctl=$(grep -E '^CHIP .*\.o\.' "$O/ctl.log" | sed 's/^CHIP [^ ]* //; s/ at [0-9]* ps$//' | sort -u | tr '\n' ';')
if [ -n "$ctl" ]; then echo "ok   control: the DE10 text on the strict chip: $ctl"; else echo "FAIL control: the DE10 text passes the strict chip"; fail=1; fi
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" 0 N=600 PH="$PH" R=2000 SKEW=500
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-110)"; fi
}
fault trfc  "the DE10's idle after a refresh"  's/state +<= STATE_IDLE_8;/state <= STATE_IDLE_5;/'
fault wrec  "the DE10's idle after a write"    's/^( +)state <= STATE_IDLE_4;/\1state <= STATE_IDLE_2;/'
fault wras  "a WRITE as early as a READ"       's/saved_wr \? STATE_WAIT2 : STATE_RW1/STATE_RW1/'
fault trcd  "no wait after ACTIVE"             's/state +<= STATE_WAIT;/state <= STATE_RW1;/'
fault init  "a short start-up"                 "s/sdram_startup_cycles= 15'd22000/sdram_startup_cycles= 15'd12100/"
fault refi  "a refresh every 9 us"             "s/cycles_per_refresh  = 14'd500/cycles_per_refresh  = 14'd960/; s/else if \(doRefresh_1\)/else if (0)/"
fault late  "the pads sampled a clock late"    's/dq_reg <= SDRAM_DQ;/late_q <= SDRAM_DQ; dq_reg <= late_q;/; s/reg \[15:0\] dq_reg;/reg [15:0] dq_reg, late_q;/'
fault oe    "the data bus never released"      's/dq_oe +<= dq_keep;.*/;/'
sed -E 's/dq_keep +<= 1;/;/' "$O/de25.sv" > "$O/keep.sv"; cmp -s "$O/de25.sv" "$O/keep.sv" && { echo "FAIL fault keep: changes nothing"; fail=1; }
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
for k in keep de25; do run "k_$k" "$O/$k.sv" 0 PH=7468 R=1600 DC=1400 N=600; done
if grep -q '^CHIP .*released\|^CHIP released' "$O/k_keep.log" && ! grep -q 'released' "$O/k_de25.log"; then echo "ok   fault keep (the bus let go with the WRITE): seen"
else echo "FAIL fault keep was not seen"; fail=1; fi
[ $fail = 0 ] && echo "taito_sdram: PASS" || { echo "taito_sdram: FAIL"; exit 1; }
