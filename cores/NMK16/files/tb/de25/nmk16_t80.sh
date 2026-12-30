#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80, rtl/third_party_gen/t80/T80s.v: 1. no net without a driver is read, and the T80s.v lines of fwdref16788.allow are such
# nets; 2. alike on every clock with the VHDL it was made of, random pins and instructions; 3. planted faults that must be seen.
# usage: tb/de25/nmk16_t80.sh   needs yosys, ghdl, iverilog; env: DE25_TB_OUT (default tb/out/de25), CLOCKS (default 300000)
set -eu
cd "$(dirname "$0")/../.."
R=$PWD; O=${DE25_TB_OUT:-tb/out/de25}/nmk16_t80; mkdir -p "$O"; O=$(cd "$O" && pwd)
V=$R/rtl/third_party_gen/t80/T80s.v; P="python3 -I $R/tb/de25/nmk16_t80.py"; ALLOW=${ALLOW:-$R/de25/tools/fwdref16788.allow}
fail=0
nets() { yosys -q -p "read_verilog $1; hierarchy -top T80s; proc; write_json $O/n.json" > "$O/yosys.log" 2>&1 && $P nets "$O/n.json" "$1" "$ALLOW"; }
nets "$V" || { echo "FAIL nets"; fail=1; }
rm -rf "$O/v"; mkdir -p "$O/v"; cd "$O/v"
for f in T80_Pack T80_ALU T80_MCode T80_Reg T80 T80s; do cp "$R/rtl/third_party/t80/$f.vhd" .; done
patch -s -p1 < "$R/rtl/third_party_gen/t80/ghdl-compat.patch"
G="--std=93 -fsynopsys -fexplicit"
for f in T80_Pack T80_ALU T80_MCode T80_Reg T80 T80s; do ghdl -a $G $f.vhd; done
ghdl -a $G "$R/tb/de25/nmk16_t80_tb.vhd"
$P stim stim.txt "${CLOCKS:-300000}"
ghdl -e $G tb; ghdl -r $G tb --ieee-asserts=disable > ghdl.log 2>&1
ver() { iverilog -g2012 -s tb -o tb.vvp "$1" "$R/tb/de25/nmk16_t80_tb.v" && vvp -n tb.vvp > vvp.log && $P cmp vhdl.txt verilog.txt; }
ver "$V" || { echo "FAIL lockstep"; fail=1; }
fault() {   # NAME SED WHAT-MUST-SEE-IT
	sed -E "$2" "$V" > "f_$1.v"
	cmp -s "$V" "f_$1.v" && { echo "FAIL fault $1 changes nothing"; fail=1; return; }
	if [ "$3" = nets ]; then nets "$PWD/f_$1.v" > "f_$1.log" && s=0 || s=1; w='reads: [1-9]'
	else ver "$PWD/f_$1.v" > "f_$1.log" && s=0 || s=1; w='^cmp: [0-9]* clocks, [1-9]'; fi
	if [ $s = 1 ] && grep -q "$w" "f_$1.log"; then echo "ok   fault $1: $(grep "$w" "f_$1.log")"; else echo "FAIL fault $1 was not seen"; fail=1; fi
}
fault noassign "19815d" nets
fault flag  's/(7845\.Y  = _0143_ \? f_in)\[7\]/\1[6]/' cmp
fault reg   "19815s/addrc\\[1\\]/addrc[0]/" cmp
fault mcode "16501s/ \\| / \\& /" cmp
fault bus   "7778s/~busrq_n/1'h0/" cmp
[ $fail = 0 ] && echo "nmk16_t80: PASS" || { echo "nmk16_t80: FAIL"; exit 1; }
