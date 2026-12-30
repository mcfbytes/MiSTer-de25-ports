#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# aw_math.sh [scratch dir] [operations]: the arithmetic that is smaller on the DE25 (de25/NOTES.md, "Logic") beside the DE10's
# text of the base commit, on random operands; each with planted faults that must be seen. Needs verilator 5 and git.
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd); W=${1:-$here/tb/out/aw_math}; N=${2:-300000}; BASE=0810391; mkdir -p "$W"
V="${VERILATOR:-verilator} --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps"
fv() { # NAME FILE N
	$V +define+MISTER_DE25 --top-module aw_fvec_tb -Mdir "$W/$1" "$2" "$W/ref.sv" "$here/de25/rtl/aw_a5_shift.sv" "$here/tb/de25/aw_fvec_tb.sv" > "$W/$1.log" 2>&1
	for s in 1 2 3; do "$W/$1/Vaw_fvec_tb" +seed=$s +n=$3 | grep -E '^(PASS|FAIL)' || echo "FAIL no result"; done > "$W/$1.txt"; }
fn() { awk '/function automatic.*accumulated_result/{p=1} p{print} /endfunction/{p=0}' "$1"; }
mac() { # NAME FILE
	{ echo "package oldp;"; git -C "$here" show $BASE:rtl/sh4/int_pipe_pkg.sv > "$W/pkg.sv"; fn "$W/pkg.sv"; echo endpackage; } > "$W/o.sv"
	{ echo '`define MISTER_DE25'; echo "package newp;"; fn "$2"; echo endpackage; } > "$W/n.sv"
	$V --top-module aw_mac_tb -Mdir "$W/$1" "$W/o.sv" "$W/n.sv" "$here/tb/de25/aw_mac_tb.sv" > "$W/$1.log" 2>&1
	"$W/$1/Vaw_mac_tb" | grep -E '^(PASS|FAIL)' > "$W/$1.txt" || echo "FAIL no result" > "$W/$1.txt"; }
good() { cat "$W/$1.txt"; ! grep -q FAIL "$W/$1.txt"; }
seen() { grep -q 'differ' "$W/$1.txt" && grep -q FAIL "$W/$1.txt" && echo "PASS planted fault $1 seen" || { echo "FAIL planted fault $1 not seen"; exit 1; }; }
plant() { sed "$2" "$1" > "$W/$3"; ! cmp -s "$1" "$W/$3" || { echo "FAIL $3: nothing planted"; exit 1; }; }
git -C "$here" show $BASE:rtl/sh4_fvec.sv | sed 's/^module sh4_fvec /module sh4_fvec_ref /' > "$W/ref.sv"
F=$here/rtl/sh4_fvec.sv; P=$here/rtl/sh4/int_pipe_pkg.sv
fv fvec "$F" "$N"; good fvec
plant "$F" "s/ - \$signed({2'd0, n8})//" row8.sv; fv row8 "$W/row8.sv" 100000; seen row8
plant "$F" "s/(7'(t\[6\]) + 7'(t\[7\]))/7'(t[6])/" row7.sv; fv row7 "$W/row7.sv" 100000; seen row7
mac mac "$P"; good mac
plant "$P" 's/{17{accumulator\[47\]}} : {1/{17{accumulator[46]}} : {1/' sign.sv; mac sign "$W/sign.sv"; seen sign
arm() { $V +define+MISTER_DE25 --top-module aw_arm_tb -Mdir "$W/$1" "$2" "$W/armref.sv" "$here/tb/de25/aw_arm_tb.sv" > "$W/$1.log" 2>&1
	for s in 1 2 3; do "$W/$1/Vaw_arm_tb" +seed=$s | grep -E '^(PASS|FAIL)' || echo "FAIL no result"; done > "$W/$1.txt"; }
git -C "$here" show $BASE:rtl/aica_arm.sv | sed 's/^module aica_arm /module aica_arm_ref /' > "$W/armref.sv"
A=$here/rtl/aica_arm.sv
arm arm "$A"; good arm
plant "$A" "s/4'h5, 4'h6, 4'h7: cin = fc;/4'h5, 4'h6: cin = fc;/" rsc.sv; arm rsc "$W/rsc.sv"; seen rsc
# the ALU is upstream's own here (one adder); the one change left is the magnitude compares' one subtraction: proven for every operand
cmpm() { printf 'module %s(input [31:0] ex_a, ex_b, input cmp_gt, cmp_sgn, output t);\n' "$1"; de25 "$2" "$3" | awk '/^wire .* cmp_(ab|ba|one) /{print} /keep.*t_mag/{sub(/\(\* keep \*\)/, ""); print; exit}'; echo 'assign t = t_mag; endmodule'; }
de25() { awk -v on="$2" '/^`(ifdef|ifndef)/{n++; k[n]=($2=="MISTER_DE25")?1:0; if(k[n]){off=(($1=="`ifdef")!=on); next}}
	/^`else/&&k[n]{off=!off; next} /^`endif/{if(k[n]){off=0; n--; next} n--} !off{print}' "$1"; }
cmp1() { cmpm gate "$2" 1 > "$W/$1.sv"; yosys -q -p "read_verilog -sv $W/gold.sv $W/$1.sv; proc; miter -equiv -make_outputs -flatten gold gate m; hierarchy -top m; opt; sat -verify -prove trigger 0 m" > "$W/$1.log" 2>&1; }
I=$here/rtl/sh4/int_pipe.sv; cmpm gold "$I" 0 > "$W/gold.sv"
cmp1 cmp "$I" && echo "PASS cmp: equal for every operand" || { tail -5 "$W/cmp.log"; echo "FAIL cmp"; exit 1; }
plant "$I" "s/(cmp_gt ^ cmp_one\[33\])/(cmp_one[33])/" gt.sv
cmp1 cmpgt "$W/gt.sv" && { echo "FAIL planted fault gt not seen"; exit 1; } || echo "PASS planted fault gt seen"
echo "PASS aw_math.sh"
