#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# d8_sdram in the DE25 form against a strict model of the board's chip, in lockstep with its DE10 text (dec8_sdram_tb.sv); a sweep of
# the SDRAM clock's phase at two sets of pad delays; then planted faults that must each fail.
# usage: tb/de25/dec8_sdram.sh [REQUESTS]   (default 60000)   needs Verilator 5 and iverilog (its preprocessor); env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-60000}
O=${DE25_TB_OUT:-tb/out/de25}/dec8_sdram
mkdir -p "$O"; O=$(cd "$O" && pwd)
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.sv" rtl/d8_sdram.sv
iverilog -E -g2012 -o "$O/de10.p" rtl/d8_sdram.sv
sed 's/\bmodule d8_sdram\b/module d8_sdram_de10/' "$O/de10.p" > "$O/de10.sv"
build() { verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-BLKANDNBLK --timescale 1ps/1ps \
		--top-module dec8_sdram_tb -GR="$3" -GCO="$4" --Mdir "$O/$1" -o sim tb/de25/dec8_sdram_model.sv "$2" "$O/de10.sv" tb/de25/dec8_sdram_tb.sv > "$O/$1.err" 2>&1 || { grep -m20 Error "$O/$1.err"; echo "FAIL dec8_sdram: $1 does not build"; exit 1; }; }
go() { d=$1 l=$2; shift 2; timeout 900 "$O/$d/sim" "$@" > "$O/$l.log" 2>&1 || true; }
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
SETS="200:0 4200:1100"      # pad delays: fast corner and slow corner (de25/NOTES.md, "Phase")
for r in $SETS; do build "t${r%:*}" "$O/de25.sv" "${r%:*}" "${r#*:}"; done
for r in $SETS; do
	go "t${r%:*}" "r${r%:*}" +n="$N" +seed="${r%:*}" +ph="$PH"
	grep -v finish "$O/r${r%:*}.log" || true; grep -q '^PASS' "$O/r${r%:*}.log" || fail=1
done
for r in $SETS; do
	w=
	for ph in $(seq 0 20); do
		go "t${r%:*}" sw +n=1800 +ph=$((ph * 1000))
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, clock out + data in ${r%:*} ps, command skew ${r#*:} ps, phases that pass (ns):$w"
	case "$w " in *" $((PH / 1000)) "*) ;; *) echo "FAIL dec8_sdram: the build's phase is outside"; fail=1 ;; esac
	case "$w " in *" 0 "*|*" 20 "*) echo "FAIL dec8_sdram: the sweep has no edge"; fail=1 ;; esac
done
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"
	cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	build f "$O/f.sv" 4200 0; go f f +n=6000 +ph="$PH"
	if grep -q '^FAIL' "$O/f.log"; then echo "ok   fault $n: $(grep -m1 -E '^(CHIP|FAIL)' "$O/f.log" | cut -c1-90)"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the pads sampled a clock late|s/^( *)always @\(posedge clk\)dq_in<=SDRAM_DQ;/\1reg[15:0] lt; always @(posedge clk)begin lt<=SDRAM_DQ;dq_in<=lt;end/
two refreshes at the start|s/init_ref==3'd7/init_ref==3'd1/
a refresh every 8.5 us|s/REFRESH_PERIOD=350/REFRESH_PERIOD=405/
an ACTIVE three clocks after a refresh|s/job==J_REFRESH&&phase==3/job==J_REFRESH\&\&phase==2/
CL2 in the mode register|s/=13'h231/=13'h221/
the same bank opened again too soon|s/bank_wait\[gfx_bank\]<=5/bank_wait[gfx_bank]<=1/
no auto precharge|s/\{2'b00,ap,1'b0/{2'b00,1'b0,1'b0/
the data bus never released|s/^( *)dq_oe_io<=16'd0;/\1;/
the write data two clocks late|s/^( *)always @\(posedge clk\)dq_out<=job_data;/\1reg[15:0] l1,l2; always @(posedge clk)begin l1<=job_data;l2<=l1;dq_out<=l2;end/
F
[ $fail = 0 ] && echo "dec8_sdram: PASS" || { echo "dec8_sdram: FAIL"; exit 1; }
