#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The macroblock workers' row cache and the DDR mux (de25/rtl/cdi_row_cache.sv, cdi_ddr_mux.sv) against a reference
# picture memory at three read latencies (cdi_rows_tb.sv), the clocks waited with and without the row read ahead, and
# planted faults, each of which must fail. usage: tb/de25/cdi_rows.sh   needs Verilator 5; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_rows; mkdir -p "$O"; O=$(cd "$O" && pwd)
run() {   # NAME CACHE MUX LAT BLOCKS [WLAT]
	verilator --binary --timing -Wno-fatal -Irtl/include --Mdir "$O/$1" --top-module cdi_rows_tb -GLAT="$4" -GBLOCKS="$5" -GWLAT="${6:-35}" \
		tb/de25/cdi_rows_tb.sv tb/de25/cdi_ll_rule.sv "$2" "$3" > "$O/$1.build" 2>&1 || { tail -20 "$O/$1.build"; echo "FAIL cdi_rows: $1 does not build"; exit 1; }
	timeout 900 "$O/$1/Vcdi_rows_tb" > "$O/$1.log" 2>&1 || true
}
C=de25/rtl/cdi_row_cache.sv; M=de25/rtl/cdi_ddr_mux.sv
fail=0
for l in 15 35 70; do
	run "lat$l" $C $M $l 300
	grep '^worker\|^PASS\|^FAIL' "$O/lat$l.log"
	grep -q '^PASS' "$O/lat$l.log" || fail=1
done
sed 's/if (s1 || s2 || s3) begin/if (1'"'"'b0) begin/' $C > "$O/noahead.sv"
cmp -s $C "$O/noahead.sv" && { echo "FAIL cdi_rows: the row-ahead edit changes nothing"; fail=1; }
run noahead "$O/noahead.sv" $M 35 300
echo "without the row ahead:"; grep '^worker\|^PASS\|^FAIL' "$O/noahead.log"
# the picture being built read 3 words at a time, as upstream does, and a slower write answer: what the line's end buys
sed 's/own_v <= 1.b1;/own_v <= 1'"'"'b0;/' $C > "$O/longrow.sv"
cmp -s $C "$O/longrow.sv" && { echo "FAIL cdi_rows: the long-row edit changes nothing"; fail=1; }
for w in 35 70; do
	run "short$w" $C $M 35 300 $w;                 echo "write answer $w:"; grep '^worker\|^PASS\|^FAIL' "$O/short$w.log"
	run "long$w" "$O/longrow.sv" $M 35 300 $w;     echo "write answer $w, rows not cut:"; grep '^worker\|^PASS\|^FAIL' "$O/long$w.log"
	grep -q '^PASS' "$O/short$w.log" && grep -q '^PASS' "$O/long$w.log" || fail=1
done
fault() {   # NAME WHAT FILE SED
	sed -e "$4" "$3" > "$O/$1.sv"
	cmp -s "$3" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	if [ "$3" = $C ]; then run "$1" "$O/$1.sv" $M 35 100; else run "$1" $C "$O/$1.sv" 35 100; fi
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2) fails: $(grep -m1 '^FAIL' "$O/$1.log" || echo 'no verdict')"; fi
}
# ord as a block RAM: Quartus moves ord_r into the RAM's address register, loaded by a pop only and unknown at power-up
# (its warning 20223). The mux must keep ord out of a RAM, or it is judged in that form.
ram() { sed -e 's/= ord\[ord_r\[LOG-1:0\]\];/= ord[ord_ra]; reg [LOG-1:0] ord_ra = 4'"'"'d'"$1"';/' \
	-e 's/^\(	if (last) ord_r <= .*\)$/\1\n	if (last) ord_ra <= ord_r[LOG-1:0] + 1'"'"'d1;/' $M; }
ram 0 > "$O/ram0.sv"; ram 5 > "$O/ram5.sv"
[ "$(grep -c 'ord_ra' "$O/ram5.sv")" = 2 ] || { echo "FAIL cdi_rows: the block RAM edit does not fit the mux"; fail=1; }
run ram0 $C "$O/ram0.sv" 35 100; run ram5 $C "$O/ram5.sv" 35 100
if grep -q '^PASS' "$O/ram0.log" && ! grep -q '^PASS' "$O/ram5.log"; then
	echo "ok   ord as a block RAM: right from address 0, fails from address 5: $(grep -m1 '^FAIL' "$O/ram5.log" || echo 'no verdict')"
else echo "FAIL cdi_rows: ord as a block RAM: $(grep -h '^PASS\|^FAIL' "$O/ram0.log" "$O/ram5.log" | tr '\n' ' ')"; fail=1; fi
grep -q '^(\* ramstyle = "logic" \*) reg .* ord ' $M && echo "ok   ord is kept in registers" ||
	{ echo "FAIL cdi_rows: ord may become a block RAM, whose first address is unknown"; fail=1; }
fault early "an answer one word too soon"          $C 's/got > w_w/got >= w_w/'
fault clear "the cache is not cleared"             $C 's/if (invalidate || reset) begin/if (reset) begin/'
fault route "words to the wrong user"              $M 's/last = got + 8.d1 == head\[7:0\]/last = got == head[7:0]/'
[ $fail = 0 ] && echo "cdi_rows: PASS" || { echo "cdi_rows: FAIL"; exit 1; }
