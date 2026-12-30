#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# snk_sdram_a5 on a strict chip model, clock for clock beside rtl/mem/sdram.vhd (snk_sdram_tb.sv), at the ends of what the pads of this board's
# fits show; then every whole nanosecond of the two clock phases; then planted faults that must each fail.
# usage: tb/de25/snk_sdram.sh [REQUESTS]   (default 30000)   needs verilator and ghdl; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-30000}
O=${DE25_TB_OUT:-tb/out/de25}/snk_sdram; mkdir -p "$O/w"; O=$(cd "$O" && pwd)
D=de25/rtl/snk_sdram_a5.sv
TOP=$(sed -n 's/^set_global_assignment -name SYSTEMVERILOG_FILE.* \.\.\/\([a-z0-9]*\.sv\) \]$/\1/p' de25/files_de25.qip)
RW=$(sed -n 's/^snk_sdram_a5 #(\.READ_WAIT(\([0-9]\))).*/\1/p' "$TOP"); RW=${RW:-5}
PH=$(sed -n 's/^72\.0* 72\.0*@\([0-9]*\)ps 72\.0*@[0-9]*ps$/\1/p' de25/core_mhz); CP=$(sed -n 's/^72\.0* 72\.0*@[0-9]*ps 72\.0*@\([0-9]*\)ps$/\1/p' de25/core_mhz)
[ -n "$PH" ] && [ -n "$CP" ] || { echo "FAIL snk_sdram: de25/core_mhz not read"; exit 1; }
# the DE10's controller; GHDL cannot be given a real generic, so a copy has it as its default
tr -d '\r' < rtl/mem/sdram.vhd | sed 's/CLK_FREQ : real;/CLK_FREQ : real := 72.0;/' > "$O/sdram.vhd"
tr -d '\r' < rtl/mem/math.vhd > "$O/math.vhd"
ghdl -a --std=08 -frelaxed --workdir="$O/w" "$O/math.vhd" "$O/sdram.vhd"
ghdl --synth --std=08 -frelaxed --workdir="$O/w" --out=verilog sdram > "$O/ref.v" 2> "$O/ref.err"
sed -i 's/^module sdram$/module sdram_de10/' "$O/ref.v"
grep -q '^module sdram_de10' "$O/ref.v" || { echo "FAIL snk_sdram: no netlist of the DE10's controller"; exit 1; }
CAPT=; OE='ref_.write_pad_oe[0]'
! grep -q capture_clk "$O/sdram.vhd" || { CAPT=-DCAPTURE; OE='ref_.dq_oe'; }
build() {   # NAME DUT
	verilator --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --x-initial 0 --timescale 1ps/1ps --top-module snk_sdram_tb \
		"-DREFOE=$OE" -DRW="$RW" $CAPT --Mdir "$O/$1" -o sim "$O/ref.v" "$2" tb/de25/snk_sdram_model.sv tb/de25/snk_sdram_tb.sv > "$O/$1.build" 2>&1 ||
		{ grep -A3 '%Error' "$O/$1.build" | head -20; echo "FAIL snk_sdram: $1 does not build"; exit 1; }
}
go() { b=$1; shift; timeout 600 "$O/$b/sim" "$@" > "$O/log" 2>&1 || true; }
fail=0
build dut $D
# clock out, commands out, data in: clock out + data in is 1.5 to 4.3 ns, the commands 3.1 ns before to 0.9 ns after the clock
C1="+DC=1000 +DO=0 +DI=500"; C2="+DC=3100 +DO=0 +DI=1200"; C3="+DC=1000 +DO=1900 +DI=500"; C4="+DC=3100 +DO=4000 +DI=1200"
i=0
for c in "$C1" "$C2" "$C3" "$C4"; do for m in 0 1 2; do
	i=$((i + 1)); n=$N; [ $m != 2 ] || n=$((N / 20))
	# shellcheck disable=SC2086
	go dut +PH="$PH" +CP="$CP" $c +MODE=$m +N=$n +SEED=$i
	r=$(grep -m1 '^PASS\|^FAIL snk' "$O/log" || echo "FAIL no verdict"); echo "pads $c, requests $m: $r"
	case $r in PASS*) ;; *) grep -m5 CHIP "$O/log" || true; fail=1;; esac
done; done
sweep() {   # WHAT  P-expression  C-expression: the whole nanoseconds that pass at all four corners
	w=
	for t in $(seq 0 13); do
		p=$(($2)); q=$(($3)); ok=1
		for c in "$C1" "$C2" "$C3" "$C4"; do
			# shellcheck disable=SC2086
			go dut +PH=$((p + 1)) +CP=$((q + 1)) $c +N=1500; grep -q '^PASS' "$O/log" || { ok=0; break; }
		done
		[ $ok = 0 ] || w="$w $t"
	done
	echo "$1:$w ns"; W="$w "
}
sweep "SDRAM_CLK, the sample $((CP - PH)) ps after it, passes at all pads with a phase of" 't * 1000' 't * 1000 + CP - PH'
case $W in *" $((PH / 1000 - 1)) $((PH / 1000)) $((PH / 1000 + 1)) "*) ;; *) echo "FAIL snk_sdram: $PH ps is at the edge of the window"; fail=1;; esac
sweep "the sample, SDRAM_CLK at $PH ps, passes with a phase of" "$PH" 't * 1000'
case $W in *" $((CP / 1000 - 1)) $((CP / 1000)) $((CP / 1000 + 1)) "*) ;; *) echo "FAIL snk_sdram: $CP ps is at the edge of the window"; fail=1;; esac
while IFS='|' read -r n e; do
	sed -E "$e" $D > "$O/fault.sv"; cmp -s $D "$O/fault.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	build fault "$O/fault.sv"
	# shellcheck disable=SC2086
	go fault +PH="$PH" +CP="$CP" $C1 +N=3000
	if grep -q '^FAIL snk' "$O/log"; then echo "ok   fault $n: $(grep -m1 -E '^(CHIP|FAIL)' "$O/log" | cut -c1-90)"; else echo "FAIL fault $n was not seen: $(tail -1 "$O/log")"; fail=1; fi
done <<'F'
the DE10's REFRESH, a clock later|s/if \(refresh_ahead\)/if (next_state == REFRESH \&\& state != REFRESH)/
two refreshes at the start|s/INIT_REFRESHES = 8/INIT_REFRESHES = 2/
one clock from ACTIVE to READ|s/ACTIVE_WAIT = 2/ACTIVE_WAIT = 1/
one clock less for a WRITE|s/WRITE_WAIT = 5/WRITE_WAIT = 4/
a refresh every 8.1 us|s/REFRESH_INTERVAL = 551/REFRESH_INTERVAL = 575/
CL3 in the mode register|s/13'h021/13'h031/
no auto precharge|s/4'b0010, addr_reg/4'b0000, addr_reg/
the two words of a WRITE changed over|s/\? data_reg\[15:0\] : data_reg\[31:16\]/? data_reg[31:16] : data_reg[15:0]/
the sample a clock late|s/sampled_data <= dq_in;/sampled_data <= late0; reg [15:0] late0; always @(posedge clk) late0 <= dq_in;/
the select lifted with a command on the pins|s/sdram_cs_n = 1'b0/sdram_cs_n = cmd == CMD_REFRESH/
F
[ $fail = 0 ] && echo "snk_sdram: PASS" || { echo "snk_sdram: FAIL"; exit 1; }
