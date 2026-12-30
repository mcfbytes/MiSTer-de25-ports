#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/start_a5.v: whatever the moment of the lock, both dividers first count at one common edge of 48 and 32 MHz. 126 moments, one
# every ns over two periods of the pair, with clk32's toggle in either state. Two planted faults must be seen.
# usage: tb/de25/frontline_start.sh   (Icarus)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/frontline_start; mkdir -p "$O"
cat > "$O/tb.sv" <<'EOT'
`timescale 1ps/1ps
module tb;
reg c48 = 0, c32 = 0, lock = 0; wire r48, r32; integer m, bad = 0, n = 0, i; reg [63:0] t48, t32;
always begin {c48, c32} = 2'b11; #10416 c48 = 0; #5209 c32 = 0; #5208 c48 = 1; #10417 {c48, c32} = 2'b01; #10417 c48 = 1; #5208 c32 = 0; #5208 c48 = 0; #10417; end
start_a5 dut(.clk48(c48), .clk32(c32), .locked(lock), .run48(r48), .run32(r32));
always @(posedge c48) if (r48 && t48 == 0) t48 = $time;
always @(posedge c32) if (r32 && t32 == 0) t32 = $time;
initial begin
	t48 = 0; t32 = 0;
	for (m = 0; m < 126; m = m + 1) begin
		lock = 0; @(posedge c48); @(posedge c32); @(posedge c48);
		force dut.run32 = 0; force dut.run48 = 0; force dut.go = 0; dut.tog = m[0]; @(posedge c32); #1;
		release dut.run32; release dut.run48; release dut.go; repeat (4) @(posedge c48);
		t48 = 0; t32 = 0; #(m * 1000 + 300) lock = 1; repeat (60) @(posedge c48); #1;
		n = n + 1; if (t48 == 0 || t48 != t32) bad = bad + 1;
	end
	$display("%s: start_a5, %0d of %0d locks do not start both dividers at one edge", bad == 0 ? "PASS" : "FAIL", bad, n); $finish;
end
endmodule
EOT
go() { iverilog -g2012 -o "$O/t.vvp" "$O/tb.sv" "$1" && vvp -n "$O/t.vvp"; }
fail=0
go de25/rtl/start_a5.v | grep '^PASS' || fail=1
for f in "s/ph == 2'd1) go/ph == 2'd2) go/" 's/if (go \&\& ph == 2.d2) run48/if (n == 4\x27d15) run48/'; do
	sed "$f" de25/rtl/start_a5.v > "$O/f.v"; if cmp -s "$O/f.v" de25/rtl/start_a5.v; then echo "FAIL fault: nothing changed"; fail=1; fi
	if go "$O/f.v" | grep -q '^FAIL: start_a5'; then echo "ok   fault seen: $f"; else echo "FAIL fault not seen: $f"; fail=1; fi
done
[ $fail = 0 ] && echo "PASSED: frontline_start" || { echo "FAILED: frontline_start"; exit 1; }
