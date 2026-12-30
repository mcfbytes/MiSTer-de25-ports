#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/mem/sdram.sv in its DE25 form at 96.6 MHz against a strict chip model, in lockstep with its DE10 text (narc_sdram_tb.sv);
# the read window and a sweep of SDRAM_CLK's phase; then planted faults that must each fail.
# usage: tb/de25/narc_sdram.sh [REQUESTS]   (default 20000)   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-20000}
O=${DE25_TB_OUT:-tb/out/de25}/narc_sdram
mkdir -p "$O"
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/mem/sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/mem/sdram.sv
# iverilog wants a cast that both Quartus and Verilator do without
sed -i -E "s/state <= is_write \? ST_WR : ST_RD;/if (is_write) state <= ST_WR; else state <= ST_RD;/" "$O/de25.sv" "$O/de10.p"
sed -E 's/^module sdram\b/module sdram_de10/' "$O/de10.p" > "$O/de10.sv"
run() {   # NAME DUT PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Pnarc_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s narc_sdram_tb -o "$O/$n.vvp" tb/de25/narc_sdram_model.sv "$d" "$O/de10.sv" \
		tb/de25/narc_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL narc_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
	grep -q '^phase' "$O/$n.log" || { tail -3 "$O/$n.log"; echo "FAIL narc_sdram: $n did not run"; fail=1; }
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
for b in 0 1; do
	run "main$b" "$O/de25.sv" N="$N" PH="$PH" R=3500 SEED="$((b + 7))" BUSY="$b"
	cat "$O/main$b.log"; grep -q '^PASS' "$O/main$b.log" || fail=1
done
# tOH: the sheet's 1.8 ns, and the 3.8 ns that clean runs of other controllers on the board show (de25/NOTES.md, "Phase")
for oh in 1800 3800; do
	w=
	for r in 400 1200 1600 2800 3600 4200 6000 7000 8000; do
		run win "$O/de25.sv" N=500 QUICK=1 PH="$PH" R="$r" OH="$oh"
		if grep -q '^PASS' "$O/win.log"; then w="$w $r"; fi
	done
	echo "read window at $PH ps, tOH $oh ps: clean with a round trip (clock out + data in) of$w ps"
done
for r in 1600 3000 4200; do
	w=
	for ph in 0 1 2 3 4 5 6 7 8 9 10; do
		run sw "$O/de25.sv" N=500 QUICK=1 PH=$((ph * 1000)) R="$r" OH=3800
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "phase, round trip $r ps, tOH 3.8 ns: clean at$w ns of 10.3"
	case "$w " in *" 5 "*) ;; *) echo "FAIL narc_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*|*" 10 "*) echo "FAIL narc_sdram: the sweep has no edge"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" N=1000 QUICK=1 PH="$PH" R=3500
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault open "a refresh that leaves the rows marked open" "/precharge ALL banks/{n;s/row_open\[b\] <= 1'b0;/;/}"
fault row  "a row hit in the wrong row"      's/\(row_open\[bk\] && \(row_addr\[bk\] == rw\)\)/(row_open[bk])/'
fault rp   "ACTIVE two clocks early after a precharge" "s/prew_cnt <= 3'd2; state <= ST_PREB;/prew_cnt <= 3'd0; state <= ST_PREB;/"
fault rcd  "a READ two clocks after ACTIVE" 's/ST_RCD1: state <= ST_RCD2;/ST_RCD1: if (is_write) state <= ST_WR; else state <= ST_RD;/'
fault cap  "data taken a clock early"       's/if \(cl_pipe\[3\]\) begin/if (cl_pipe[2]) begin/'
fault refi "a refresh every 8.3 us"         "s/ref_cnt == 10'd700/ref_cnt == 10'd800/"
fault rfc  "ACTIVE five clocks after REFRESH" "s/ref_pend <= 1'b0; refw_cnt <= 3'd6;/ref_pend <= 1'b0; refw_cnt <= 3'd3;/"
fault cl   "CL3 in the mode register"       "s/13'b000_0_00_010_0_000/13'b000_0_00_011_0_000/"
fault dqm  "byte masks lost"                "s/dqm <= ~be_r;/dqm <= 2'b00;/"
fault oe   "the data bus never released"    "s/^( *)dq_oe <= 1'b0;/\1dq_oe <= dq_oe;/"
fault din  "a RAM write with the loader's data" 's/din_r <= main_din;/din_r <= wr_din;/'
fault chip1 "a deselect that the second chip takes as a command" "s/CMD_NOP=4'b1111/CMD_NOP=4'b1011/"
[ $fail = 0 ] && echo "narc_sdram: PASS" || { echo "narc_sdram: FAIL"; exit 1; }
