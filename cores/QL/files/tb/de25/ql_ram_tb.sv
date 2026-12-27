// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/dpram_a5.sv and mgc_rom_a5.sv on a model of altera_syncram (ql_syncram.sv), against what rtl/dpram.v and mgc_rom.v promise:
// 16-bit words with a write enable for each byte, read data one clock after the address, and two clocks for the ROM.
// A read of the word being written is undefined there (DONT_CARE), so the model answers with x and the bench skips it.
`timescale 1ns/1ps
module ql_ram_tb;
reg clk = 0; always #5 clk = ~clk;
reg  [16:0] wa = 0, ra = 0; reg [15:0] d = 0; reg we = 0; reg [1:0] be = 0;
wire [15:0] q17, q15, qr;
dpram #(17, 88000) mdv(.wrclock(clk), .wraddress(wa), .wren(we), .byteena_a(be), .data(d), .rdclock(clk), .rdaddress(ra), .q(q17));
dpram #(15) vram(.wrclock(clk), .wraddress(wa[14:0]), .wren(we), .byteena_a(be), .data(d), .rdclock(clk), .rdaddress(ra[14:0]), .q(q15));
mgc_rom rom(.clock(clk), .address(ra[14:0]), .q(qr));
reg [15:0] s17 [0:87999], s15 [0:32767], e17, e15; reg [14:0] r1 = 0, r2 = 0; reg skip;
integer i, bad = 0, n = 0, seed = 1;
initial begin
	for (i = 0; i < 88000; i = i + 1) s17[i] = 0;
	for (i = 0; i < 32768; i = i + 1) s15[i] = 0;
	for (n = 0; n < 400000; n = n + 1) begin
		#1;
		we = $unsigned($random(seed)) % 2; be = $random(seed); d = $random(seed);
		wa = $unsigned($random(seed)) % (n < 200000 ? 64 : 88000);
		ra = $unsigned($random(seed)) % (n < 200000 ? 64 : 88000);
		skip = we && wa[14:0] == ra[14:0]; e17 = s17[ra]; e15 = s15[ra[14:0]];
		@(posedge clk); r2 = r1; r1 = ra[14:0];
		if (we && be[0]) begin s17[wa][7:0] = d[7:0]; s15[wa[14:0]][7:0] = d[7:0]; end
		if (we && be[1]) begin s17[wa][15:8] = d[15:8]; s15[wa[14:0]][15:8] = d[15:8]; end
		@(negedge clk);
		if (!skip && (q17 !== e17 || q15 !== e15)) bad = bad + 1;
		if (n > 2 && qr !== (r2 * 32'd40503 + 32'd1443) % 65536) bad = bad + 1;
	end
	$display("%s ql_ram: %0d clocks, %0d wrong words", bad ? "FAIL" : "PASS", n, bad);
	$finish;
end
endmodule
