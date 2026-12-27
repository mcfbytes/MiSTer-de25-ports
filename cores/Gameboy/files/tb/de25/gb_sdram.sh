#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv under MISTER_DE25 on a strict chip model (gb_sdram_model.sv: tRCD, tRP, tRAS, tRC, tRFC, tRRD, a pending
# precharge, setup, hold, DQ driven twice) with random CPU, save and refresh traffic, at the SDRAM_CLK phases of the
# expected window and two CPU cycle lengths, and with the machine paused (refresh from speedcontrol, savestate reads and
# writes). The read data must change on a clk_sys edge only: Gameboy_DE25.sdc gives them two clk_ram. Then each planted fault must fail.
# usage: tb/de25/gb_sdram.sh   (needs Icarus Verilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gb_sdram
command -v iverilog >/dev/null 2>&1 || { echo "tb/de25/gb_sdram.sh: needs Icarus Verilog (iverilog, vvp)" >&2; exit 2; }
mkdir -p "$O"
fails=0
arm() { # NAME CONTROLLER PARAMS...
	n=$1 c=$2; shift 2; P=""
	for p in "$@"; do P="$P -Pgb_sdram_tb.$p"; done
	: > "$O/$n.log"
	sed 's/^localparam STATE_/localparam [2:0] STATE_/' "$c" > "$O/c.sv"   # Icarus widens an untyped localparam's sum to 32 bits
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 $P -s gb_sdram_tb -o "$O/sim.vvp" tb/de25/gb_sdram_tb.sv tb/de25/gb_sdram_model.sv "$O/c.sv" \
		de25/rtl/gb_a5_save_gate.sv sys/de25/de25_sdram_clk.sv > "$O/$n.cc" 2>&1 || { cat "$O/$n.cc"; return 1; }
	vvp -n "$O/sim.vvp" > "$O/$n.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$n.log"
}
S=rtl/sdram.sv
run() { if arm "$@"; then echo "ok   $1: $(grep '^ch0' "$O/$1.log")"; else echo "FAIL $1"; tail -14 "$O/$1.log"; fails=$((fails + 1)); fi; }
run ph11000 $S
for p in 9080 10000 12000 13400; do run "ph$p" $S PH=$p N=8000 "SEED=$p"; done
run normal $S PERIOD=32 N=8000 SEED=7
run pause $S PAUSE=1 N=20000 SEED=3
if arm pause_raw $S PAUSE=1 REFREG=0 N=20000 SEED=3 || ! grep -q 'dout off clk_sys' "$O/pause_raw.log"; then
	echo "FAIL pause without Gameboy.sv's register: not caught"; fails=$((fails + 1))
else echo "ok   pause without Gameboy.sv's register: caught, $(grep '^ch0' "$O/pause_raw.log")"; fi
grep '^model' "$O/ph11000.log"
nf=0
while IFS='|' read -r name expr; do
	case $name in ''|'#'*) continue;; esac
	nf=$((nf + 1))
	sed "$expr" $S > "$O/f_$name.sv"
	if cmp -s $S "$O/f_$name.sv"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if arm "fault_$name" "$O/f_$name.sv" N=6000; then echo "FAIL fault $name: not caught"; fails=$((fails + 1)); else echo "ok   fault $name: caught"; fi
done <<'F'
trcd_1|s/^localparam RASCAS_DELAY   = 3'd2;/localparam RASCAS_DELAY = 3'd1;/
early_idle|s/^localparam STATE_LAST  = STATE_READY; /localparam STATE_LAST  = STATE_READY-2'd3; /
wrong_byte|s/(~ch0_word & a\[0\]) ? {data_reg/(1'b0) ? {data_reg/
dqm_swap|s/{we & ~ds & ~a\[0\], we & ~ds & a\[0\]}/{we \& ~ds \& a[0], we \& ~ds \& ~a[0]}/
stale_word|s/last_a\[0\] <= wr\[0\] ? '1 : ch0_addr/last_a[0] <= ch0_addr/
no_refresh|s/{2'b0X, MODE_NORMAL, STATE_START}: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH/{2'b0X, MODE_NORMAL, STATE_START}: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP/
no_wait|s/11'h7ff;/11'd40;/;s/reset <= '1;/reset <= 11'd40;/
no_init_refresh|s/(reset >= 3 && reset <= 12) ? CMD_AUTO_REFRESH/(1'b0) ? CMD_AUTO_REFRESH/
no_oe|s/dq_oe  <= (/dq_oe  <= 1'b0 \& (/
no_gate|s/ && ch1_ok) begin/) begin/
F
[ $fails -eq 0 ] && echo "PASSED: gb_sdram, $((nf + 1)) planted faults caught" || { echo "FAILED: gb_sdram ($fails)"; exit 1; }
