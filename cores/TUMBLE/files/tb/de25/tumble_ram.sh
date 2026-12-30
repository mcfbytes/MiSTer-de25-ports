#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAM texts of the DE25 build and the FIR's against the DE10 build's (tumble_ram_tb.v).
# usage: tb/de25/tumble_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
out=${DE25_TB_OUT:-tb/out/de25}/tumble_ram; mkdir -p "$out"; out=$(cd "$out" && pwd)
R=rtl/jtframe/ram N=de25/rtl/jtframe_de25_dual_ram.v H=rtl/hiscore.v B=rtl/jtframe/sound/jtframe_fir.v
sed -n '/^module dpram_hs/,$p' $H > "$out/hs.v"
SRC="$R/jtframe_dual_ram.v $R/jtframe_ram.v $R/jtframe_rpwp_ram.v $out/hs.v"
# shellcheck disable=SC2086
iverilog -E -g2012 -DSIMULATION -o "$out/gold.v" $SRC $B
sed -i 's/\bjtframe_dual_ram\(_cen\)\?\b/gold_ram\1/g; s/\bjtframe_ram\b/gold_sram/g; s/\bjtframe_rpwp_ram\b/gold_rpwp/g; s/\bdpram_hs\b/gold_hs/g
	s/\bjtframe_fir\b/gold_fir/g' "$out/gold.v"
cp rtl/tumble/tumble_fir_192k_4k.hex "$out/"
bad=0
want() {   # <PASS|FAIL> <what> <array file>
	# shellcheck disable=SC2086
	iverilog -g2012 -s test -DMISTER_DE25 -DJTFRAME_DE25_RAMX -DJTFRAME_DE25_CLKCHECK -o "$out/r.vvp" tb/de25/tumble_ram_tb.v "$out/gold.v" $SRC $B "$3"
	r=$(cd "$out" && vvp -n r.vvp) || true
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
sed 's/hist_r\[pt_wr\] <= r_in;/hist_l[pt_wr] <= r_in;/' $B > "$out/fir.v"
cmp -s "$out/fir.v" $B && { echo "BAD  the FIR's fault changed nothing"; bad=1; }
B=$out/fir.v; want FAIL "fault: the FIR's two histories mixed up" $N
rm -f "$out"/r.vvp
[ $bad = 0 ] && echo "tumble_ram: PASS" || { echo "tumble_ram: FAIL"; exit 1; }
