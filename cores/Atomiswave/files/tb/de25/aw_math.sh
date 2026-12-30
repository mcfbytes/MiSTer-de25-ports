#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# aw_math.sh [scratch dir] [operations]: the arithmetic that is smaller on the DE25 (de25/NOTES.md, "Logic") beside the DE10's
# text of the base commit, on random operands; each with planted faults that must be seen. Needs verilator 5 and git.
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd); W=${1:-$here/tb/out/aw_math}; N=${2:-300000}; BASE=9f85fb0; mkdir -p "$W"
V="${VERILATOR:-verilator} --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps"
fv() { # NAME FILE N
	$V +define+MISTER_DE25 --top-module aw_fvec_tb -Mdir "$W/$1" "$2" "$W/ref.sv" "$here/tb/de25/aw_fvec_tb.sv" > "$W/$1.log" 2>&1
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
# de25 FILE: the text the DE25 sees, the `ifdef MISTER_DE25 parts settled and every other line kept
de25() { awk '/^`(ifdef|ifndef)/{n++; o[n]=on; k[n]=($2=="MISTER_DE25")?(($1=="`ifdef")?1:2):0; if(k[n]){on=off+0?0:(k[n]==1); off=!on; s[n]=1; next}}
	/^`else/&&k[n]{off=!off; next} /^`endif/{if(k[n]){off=0; n--; next} n--} !off{print}' "$1"; }
# cut NAME FILE: the text of EX's adders cut out of int_pipe.sv into a module of its own
cut() { printf 'module %s import int_pipe_pkg::*; (input alu_op_t op, input logic [31:0] ex_a, ex_b, input logic ex_t, div_add, output logic [31:0] r, output logic we, v, c, output logic [32:0] dw);\n' "$1"
	echo 'struct packed { alu_op_t alu_op; } idex; assign idex.alu_op = op; logic [31:0] arith_result, div_result; assign div_result = div_wide[31:0]; logic arith_t_we, arith_t_value;'
	awk '/^logic .*alu_wide;/{p=1} /^logic .*div_result;/{next} p{print} /^    div_add_c = /{e=1} p&&e&&/endfunction/{exit}' "$2"
	echo 'always_comb begin'; grep '^    div_wide' "$2"; echo end
	awk '/^    \/\/ARITH unit/{p=1; print "always_comb begin"} /^    \/\/LOGIC unit/{exit} p&&l!=""{print l} p{l=$0}' "$2"
	awk '/^wire .* cmp_ab /{p=1} p{print} p&&/keep.*t_mag/{exit}' "$2"
	echo 'assign r = arith_result; assign we = arith_t_we; assign v = arith_t_value; assign c = t_mag; assign dw = div_wide; endmodule'; }
alu() { de25 "$2" > "$W/$1_t.sv"; cut alu_new "$W/$1_t.sv" > "$W/$1_n.sv"
	$V +define+MISTER_DE25 --top-module aw_alu_tb -Mdir "$W/$1" "$P" "$W/alu_o.sv" "$W/$1_n.sv" "$here/tb/de25/aw_alu_tb.sv" > "$W/$1.log" 2>&1
	"$W/$1/Vaw_alu_tb" | grep -E '^(PASS|FAIL)' > "$W/$1.txt" || echo "FAIL no result" > "$W/$1.txt"; }
I=$here/rtl/sh4/int_pipe.sv; git -C "$here" show $BASE:rtl/sh4/int_pipe.sv > "$W/ip.sv"; cut alu_old "$W/ip.sv" > "$W/alu_o.sv"
alu alu "$I"; good alu
plant "$I" "s/ALU_NEGC:           begin ar_op = 2'd2; ar_cin = !ex_t/ALU_NEGC:           begin ar_op = 2'd2; ar_cin = ex_t/" negc.sv; alu negc "$W/negc.sv"; seen negc
plant "$I" "s/(cmp_gt ^ cmp_one\[33\])/(cmp_one[33])/" gt.sv; alu gt "$W/gt.sv"; seen gt
echo "PASS aw_math.sh"
