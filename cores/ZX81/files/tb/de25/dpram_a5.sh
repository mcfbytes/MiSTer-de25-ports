#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/dpram_a5.sv against a model of rtl/dpram.v's altsyncram (dpram_a5_tb.sv): random traffic on both ports of a RAM
# without contents, and of one with contents for each INIT_WR. Both ports on one word with a write is undefined on both
# boards, so that read is not compared. Nothing here is this core's own: it goes with the wrapper to another core.
#   good  must pass   late, wide  planted faults (a late read; a write past the depth let through): must fail
# usage: tb/de25/dpram_a5.sh   (needs Icarus Verilog 12)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/dpram_a5
rm -rf "$O" && mkdir -p "$O"
python3 -I -c 'print("\n".join("%02x" % ((37 * i + 5) & 255) for i in range(48)))' > "$O/init.hex"
cp de25/rtl/dpram_a5.sv "$O/good.sv"
sed 's/^module dpram /module dpram_late /' de25/rtl/dpram_a5.sv > "$O/late.sv"
cat >> "$O/late.sv" <<'EOF'
module dpram #(parameter DATAWIDTH=8, ADDRWIDTH=8, NUMWORDS=1<<ADDRWIDTH, MEM_INIT_FILE="", INIT_WR="B") (
	input wire clock, input wire [ADDRWIDTH-1:0] address_a, address_b, input wire [DATAWIDTH-1:0] data_a, data_b,
	input wire wren_a, wren_b, output reg [DATAWIDTH-1:0] q_a, output wire [DATAWIDTH-1:0] q_b);
wire [DATAWIDTH-1:0] qa;
dpram_late #(DATAWIDTH, ADDRWIDTH, NUMWORDS, MEM_INIT_FILE, INIT_WR) u (clock, address_a, data_a, wren_a, qa, address_b, data_b, wren_b, q_b);
always @(posedge clock) q_a <= qa;
endmodule
EOF
sed 's/wr_en && (wr_top < NUMWORDS)/wr_en/' de25/rtl/dpram_a5.sv > "$O/wide.sv"
for n in late wide; do ! cmp -s "$O/$n.sv" de25/rtl/dpram_a5.sv || { echo "dpram_a5: FAIL, $n plants nothing"; exit 1; }; done
fail=0
for n in good late wide; do
	iverilog -g2012 -s tb -DZX_HEX="\"$O/init.hex\"" -o "$O/$n.vvp" tb/de25/dpram_a5_tb.sv "$O/$n.sv" de25/rtl/ram_a5.sv \
		tb/de25/zx81_stubs.sv > "$O/$n.log" 2>&1 || { cat "$O/$n.log"; echo "dpram_a5: FAIL, $n does not compile"; exit 1; }
	vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
	if grep -q '^END .* 0 errors$' "$O/$n.log" && ! grep -q '^FAIL' "$O/$n.log"; then r=PASS; else r=FAIL; fi
	echo "dpram_a5 $n: $(grep '^END' "$O/$n.log" || tail -1 "$O/$n.log")"
	[ "$n" = good ] && want=PASS || want=FAIL
	[ "$n" = good ] || grep -q '^FAIL .*wanted\|^FAIL altera_syncram' "$O/$n.log" || { echo "dpram_a5: $n shows no wrong word"; fail=1; }
	[ $r = $want ] || { echo "dpram_a5: $n should $want"; fail=1; }
done
[ $fail = 0 ] && echo "dpram_a5: PASS" || { echo "dpram_a5: FAIL"; exit 1; }
