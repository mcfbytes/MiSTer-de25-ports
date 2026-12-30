#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAM texts of the DE25 build, the credits' ROM and the sound CPU's bus against the DE10 build's (spy_ram_tb.v).
# usage: tb/de25/spy_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
out=${DE25_TB_OUT:-tb/out/de25}/spy_ram; mkdir -p "$out"; out=$(cd "$out" && pwd)
R=rtl/vendor/jtframe_ram N=de25/rtl/jtframe_de25_dual_ram.v H=rtl/vendor/framework/hiscore/hiscore.v B=rtl/sound/spy_sound_bus.sv
sed -n '/^module dpram_hs/,$p' $H > "$out/hs.v"
SRC="$R/jtframe_dual_ram.v $R/jtframe_ram.v $R/jtframe_rpwp_ram.v $out/hs.v"
# shellcheck disable=SC2086
iverilog -E -g2012 -DSIMULATION -o "$out/gold.v" $SRC $B rtl/framework/credits/credits_rom.sv
sed -i 's/\bjtframe_dual_ram\(_cen\)\?\b/gold_ram\1/g; s/\bjtframe_ram\b/gold_sram/g; s/\bjtframe_rpwp_ram\b/gold_rpwp/g; s/\bdpram_hs\b/gold_hs/g
	s/\bspy_sound_bus\b/gold_bus/g; s/\bmodule credits_rom\b/module gold_credits/' "$out/gold.v"
C=de25/rtl/credits_rom.sv
bad=0
want() {   # <PASS|FAIL> <what> <array file>
	# shellcheck disable=SC2086
	iverilog -g2012 -s test -DMISTER_DE25 -DJTFRAME_DE25_RAMX -DJTFRAME_DE25_CLKCHECK -o "$out/r.vvp" tb/de25/spy_ram_tb.v "$out/gold.v" $SRC $B $C "$3"
	r=$(vvp -n "$out/r.vvp") || true
	printf '%s\n' "$r" | grep '^compared' | sed 's/^/       /'
	v=$(printf '%s\n' "$r" | grep -x 'PASS\|FAIL' || echo 'did not run')
	if [ "$v" = "$1" ]; then echo "ok   $2: $v"; else echo "BAD  $2: $v, expected $1"; printf '%s\n' "$r" | head; bad=1; fi
}
want PASS "each RAM text" $N
sed 's/sel1 <= we1 || pw0 \&\& pa0==addr1 || /sel1 <= we1 || /' $N > "$out/f1.v"
sed "s/wire          land0 = .*/wire          land0 = 1'b0;/" $N > "$out/f2.v"
for f in f1 f2; do cmp -s "$out/$f.v" $N && { echo "BAD  $f changed nothing"; bad=1; }; done
want FAIL "fault: no old word beside a late write" "$out/f1.v"
want FAIL "fault: port 0's writes are lost" "$out/f2.v"
sed "s/ram_q <= ram\[cpu_addr\[10:0\]\]/ram_q <= ram[cpu_addr[10:0]^1]/" $B > "$out/bus.sv"
cmp -s "$out/bus.sv" $B && { echo "BAD  the sound bus's fault changed nothing"; bad=1; }
B=$out/bus.sv; want FAIL "fault: the sound CPU's RAM one byte off" $N; B=rtl/sound/spy_sound_bus.sv
sed '0,/320.h03e31bc2/s//320'"'"'h03e31bc3/' $C > "$out/cr.sv"
cmp -s "$out/cr.sv" $C && { echo "BAD  the credits' fault changed nothing"; bad=1; }
C=$out/cr.sv; want FAIL "fault: a wrong letter in the credits" $N; C=de25/rtl/credits_rom.sv
rm -f "$out"/r.vvp
[ $bad = 0 ] && echo "spy_ram: PASS" || { echo "spy_ram: FAIL"; exit 1; }
