#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two CPUs' VHDL as Verilog netlists for the benches: OUT/tg68.v (TG68KdotC_Kernel with maincpu.sv's generics) and OUT/t80.v.
# usage: tb/de25/psikyo_vhdl.sh OUT   needs GHDL
set -eu
cd "$(dirname "$0")/../.."
O=$1; mkdir -p "$O/w"; O=$(cd "$O" && pwd); rm -f "$O"/w/*.cf
G="SR_Read(2), .VBR_Stackframe(2), .extAddr_Mode(2), .MUL_Mode(2), .DIV_Mode(2), .BitField(2), .BarrelShifter(0), .MUL_Hardware(1)"
[ "$(sed -n '/TG68KdotC_Kernel #(/,/) u_cpu/p' rtl/cpu/maincpu.sv | tr -d '\n\t ' )" = "$(printf 'TG68KdotC_Kernel #(.%s) u_cpu (' "$G" | tr -d ' ')" ] || { echo "FAIL psikyo_vhdl: maincpu.sv's generics changed"; exit 1; }
F="--std=08 -frelaxed -fsynopsys -fexplicit --workdir=$O/w"
T=rtl/cpu/tg68k Z=rtl/cpu/t80
# shellcheck disable=SC2086
ghdl -a $F $T/TG68K_Pack.vhd $T/TG68K_ALU.vhd $T/TG68KdotC_Kernel.vhd > "$O/a.log" 2>&1 || { cat "$O/a.log"; echo "FAIL psikyo_vhdl: TG68K"; exit 1; }
# shellcheck disable=SC2086
ghdl --synth $F --latches -gSR_Read=2 -gVBR_Stackframe=2 -gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=0 -gMUL_Hardware=1 \
	--out=verilog TG68KdotC_Kernel > "$O/tg68.v" 2> "$O/tg68.err" || { grep error "$O/tg68.err"; exit 1; }
sed -i 's/^module TG68KdotC_Kernel$/module TG68KdotC_Kernel #(parameter SR_Read = 0, VBR_Stackframe = 0, extAddr_Mode = 0, MUL_Mode = 0, DIV_Mode = 0, BitField = 0, BarrelShifter = 0, MUL_Hardware = 0)/' "$O/tg68.v"
grep -q '^module TG68KdotC_Kernel #' "$O/tg68.v" || { echo "FAIL psikyo_vhdl: the kernel's netlist"; exit 1; }
# the DE25's copy of T80.vhd differs in the width of one constant only
[ "$(diff $Z/T80.vhd de25/rtl/T80_a5.vhd | grep -c '^[<>]')" = 3 ] || { echo "FAIL psikyo_vhdl: T80_a5.vhd is not T80.vhd with one line changed"; exit 1; }
# shellcheck disable=SC2086
ghdl -a $F $Z/T80_Pack.vhd $Z/T80_MCode.vhd $Z/T80_ALU.vhd $Z/T80_Reg.vhd de25/rtl/T80_a5.vhd $Z/T80se.vhd > "$O/a.log" 2>&1 || { cat "$O/a.log"; echo "FAIL psikyo_vhdl: T80"; exit 1; }
# shellcheck disable=SC2086
ghdl --synth $F --latches --syn-binding -gMode=0 -gT2Write=0 -gIOWait=1 --out=verilog T80se > "$O/t80.v" 2> "$O/t80.err" || { grep error "$O/t80.err"; exit 1; }
sed -i 's/^module T80se$/module T80se #(parameter Mode = 0, T2Write = 0, IOWait = 1)/' "$O/t80.v"
grep -q '^module T80se #' "$O/t80.v" || { echo "FAIL psikyo_vhdl: the Z80's netlist"; exit 1; }
