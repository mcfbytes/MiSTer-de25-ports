#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The one RAM whose text changed, jtframe_dual_ram_cen (rtl/sound/jtframe_dual_ram.v), beside its DE10 text as jtframe_fir_mono
# uses it: one clock, port 1 only read. A read of the word being written is not compared (no_rw_check: undefined on both boards).
# usage: tb/de25/raiden_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/raiden_ram
mkdir -p "$O"
F=rtl/sound/jtframe_dual_ram.v
iverilog -E -g2012 -DMISTER_DE25 -o "$O/de25.v" $F
iverilog -E -g2012 -o "$O/de10.p" $F
sed -E 's/\bjtframe_dual_ram(_cen)?\b/&_de10/g' "$O/de10.p" > "$O/de10.v"
cat > "$O/tb.sv" <<'VEOF'
`timescale 1ns/1ns
module tb;
reg clk = 0; always #5 clk = ~clk;
reg [15:0] d = 0; reg [8:0] wa = 0, ra = 0; reg we = 0;
wire [15:0] q, q10;
integer i, n = 0, f = 0;
reg clash = 0;
jtframe_dual_ram #(.DW(16), .AW(9)) a(.clk0(clk), .clk1(clk), .data0(d), .addr0(wa), .we0(we), .q0(), .data1(16'd0), .addr1(ra), .we1(1'b0), .q1(q));
jtframe_dual_ram_de10 #(.DW(16), .AW(9)) b(.clk0(clk), .clk1(clk), .data0(d), .addr0(wa), .we0(we), .q0(), .data1(16'd0), .addr1(ra), .we1(1'b0), .q1(q10));
initial begin
	#1;
	for (i = 0; i < 512; i = i + 1) begin a.u_ram.mem[i] = i; b.u_ram.mem[i] = i; end
	for (i = 0; i < 100000; i = i + 1) begin
		@(negedge clk);
		if (i > 0 && !clash) begin n = n + 1; if (q !== q10) f = f + 1; end
		d = $urandom; wa = $urandom % 32; ra = $urandom % 32; we = $urandom;
		clash = we && wa == ra;
	end
	if (f == 0 && n > 90000) $display("PASS raiden_ram_tb: %0d reads alike", n); else $display("FAIL raiden_ram_tb: %0d of %0d differ", f, n);
	$finish;
end
endmodule
VEOF
run() { iverilog -g2012 -s tb -o "$O/$1.vvp" "$2" "$O/de10.v" "$O/tb.sv"; vvp -n "$O/$1.vvp" > "$O/$1.log"; cat "$O/$1.log"; }
run alike "$O/de25.v"
grep -q '^PASS' "$O/alike.log" || { echo "raiden_ram: FAIL"; exit 1; }
sed 's/if(cen1) qq1 <= mem\[addr1\];/if(cen1) qq1 <= mem[addr0];/' "$O/de25.v" > "$O/fault.v"
cmp -s "$O/de25.v" "$O/fault.v" && { echo "raiden_ram: FAIL, the fault changes nothing"; exit 1; }
run fault "$O/fault.v"
grep -q '^FAIL' "$O/fault.log" || { echo "raiden_ram: FAIL, a planted fault not seen"; exit 1; }
echo "raiden_ram: PASS"
