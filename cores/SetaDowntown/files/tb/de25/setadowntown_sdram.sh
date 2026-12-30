#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/memory/sdram/sdram.sv in its DE25 form at 96 MHz against a strict chip model, beside its DE10 text (setadowntown_sdram_tb.sv);
# the read window and a sweep of SDRAM_CLK's phase; then planted faults that must each fail.
# usage: tb/de25/setadowntown_sdram.sh [REQUESTS]   (default 20000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/setadowntown_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/memory/sdram/sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/memory/sdram/sdram.sv
# this iverilog takes the arm after the right one in the command casex (its own fault: Verilator reads the text as Quartus does,
# tb/de25/setadowntown_emu.sh); both texts get the same arms as ifs here
X='{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE}'
sed -i -E "/casex\(\{active,we,mode,state\}\)/,/endcase/{
	s/casex\(.*/begin $X <= CMD_NOP;/
	s/\{2'bXX, *(\w+) *, *(\w+) *\}:/if (mode == \1 \&\& state == \2)/
	s/\{2'b11, *(\w+) *, *(\w+) *\}:/if (active \&\& we \&\& mode == \1 \&\& state == \2)/
	s/\{2'b10, *(\w+) *, *(\w+) *\}:/if (active \&\& !we \&\& mode == \1 \&\& state == \2)/
	s/^[[:space:]]*default:.*//
	s/endcase/end/
}" "$O/de25.sv" "$O/de10.p"
[ "$(grep -c "if (.*mode == MODE_.*state == STATE" "$O/de25.sv")" -ge 6 ] || { echo "FAIL setadowntown_sdram: the command arms were not found"; exit 1; }
sed -E 's/^module sdram\b/module sdram_de10/' "$O/de10.p" > "$O/de10.sv"
D=; ! grep -q clk_capture "$O/de10.sv" || D=-DCAPTURE
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Psetadowntown_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $D $P -s setadowntown_sdram_tb -o "$O/$n.vvp" tb/de25/setadowntown_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/setadowntown_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL setadowntown_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
	grep -q '^phase' "$O/$n.log" || { tail -3 "$O/$n.log"; echo "FAIL setadowntown_sdram: $n did not run"; fail=1; }
}
# a copy with a short wait after power-up, for the sweeps alone
sed "s/UP_CLOCKS = 15'd20000/UP_CLOCKS = 15'd200/" "$O/de25.sv" > "$O/quick.sv"
cmp -s "$O/de25.sv" "$O/quick.sv" && { echo "FAIL setadowntown_sdram: the wait after power-up was not found"; exit 1; }
Q="QUICK=1"
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
for b in 0 1; do
	run "main$b" "$O/de25.sv" N="$N" PH="$PH" R=3500 SEED="$((b + 7))" BUSY="$b" OH=3800
	cat "$O/main$b.log"; grep -q '^PASS' "$O/main$b.log" || fail=1
done
# tOH: the sheet's 1.8 ns, and the 3.8 ns that clean runs of other controllers on the board show (de25/NOTES.md, "SDRAM")
for oh in 1800 3800; do
	w=
	for r in 400 1200 1600 2800 3600 4200 6000 7000 8000; do
		run win "$O/quick.sv" N=500 $Q PH="$PH" R="$r" OH="$oh"
		if grep -q '^PASS' "$O/win.log"; then w="$w $r"; fi
	done
	echo "read window at $PH ps, tOH $oh ps: clean with a round trip (clock out + data in) of$w ps"
	[ $oh = 1800 ] || case "$w " in *" 1600 2800 3600 4200 "*) ;; *) echo "FAIL setadowntown_sdram: the board's round trips are not covered"; fail=1 ;; esac
done
for r in 1600 3000 4200; do
	w=
	for ph in 0 1000 2000 3000 4000 5000 "$PH" 6000 7000 8000 9000 10000; do
		run sw "$O/quick.sv" N=500 $Q PH="$ph" R="$r" OH=3800
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "phase, round trip $r ps, tOH 3.8 ns: clean at$w of 10416 ps"
	case "$w " in *" $PH "*) ;; *) echo "FAIL setadowntown_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*|*" 10000 "*) echo "FAIL setadowntown_sdram: the sweep has no edge"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED [BASE [PARAMS]]
	b=${4:-$O/quick.sv} q=${5:-$Q}
	sed -E "$3" "$b" > "$O/$1.sv"
	cmp -s "$b" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	# shellcheck disable=SC2086
	run "$1" "$O/$1.sv" N=1000 $q PH="$PH" R=3500 OH=3800
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|  |FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault ras  "a WRITE on upstream's clock"    "s/STATE_WRITE  = STATE_CONT\+4'd1/STATE_WRITE  = STATE_CONT/"
fault rcd  "a READ one clock after ACTIVE"  "s/RASCAS_DELAY   = 3'd2/RASCAS_DELAY   = 3'd1/"
fault cap  "data taken a clock early"       "s/STATE_READ0  = STATE_CONT\+CAS_LATENCY\+4'd2/STATE_READ0  = STATE_CONT+CAS_LATENCY+4'd1/"
fault refi "a refresh every 8.3 us"         "s/rfs_cnt == 670/rfs_cnt == 800/; s/rfs_cnt == 335/rfs_cnt == 799/"
fault cl   "CL3 in the mode register"       "s/CAS_LATENCY, ACCESS_TYPE/3'd3, ACCESS_TYPE/"
fault dqm  "byte masks lost"                "s/dqm : 2'b00;\$/2'b00 : 2'b00;/"
fault oe   "the data bus never released"    "s/^([[:space:]]*)dq_oe   <= active/\1dq_oe   <= dq_oe || active/"
fault din  "a write's data from port 2, whoever writes" "s/dq_out  <= data;/dq_out  <= din2;/"
fault init "no refresh before the mode register" "s/reset >= 3 \&\& reset <= 12/reset > 31/"
fault up   "commands at once after power-up" "s/UP_CLOCKS = 15'd20000/UP_CLOCKS = 15'd200/" "$O/de25.sv" "QUICK=0"
[ $fail = 0 ] && echo "setadowntown_sdram: PASS" || { echo "setadowntown_sdram: FAIL"; exit 1; }
