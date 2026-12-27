// SPDX-License-Identifier: GPL-3.0-or-later
// AcornAtom.sv's `spram` as the DE25 build has it, against what upstream's altsyncram does: a read is one clock late and
// a write reads back its own data (NEW_DATA_NO_NBE_READ).
`timescale 1ns/1ps
module atom_spram_tb;
reg         clk = 0;
reg  [17:0] address = 0;
reg   [7:0] data = 0;
reg         wren = 0;
wire  [7:0] q;
reg   [7:0] mem [0:196607];
reg   [7:0] want;
reg         valid = 0;
integer     i, seed = 5, cmp = 0, wr = 0;

spram #(8, 18, 196608, " ") dut(.clock(clk), .address(address), .data(data), .wren(wren), .q(q));
always #15.625 clk = ~clk;

always @(posedge clk) begin
	if (wren) mem[address] <= data;
	want <= wren ? data : mem[address];
	valid <= 1;
end

initial begin
	for (i = 0; i < 128; i = i + 1) begin                       // the words used, written first
		@(negedge clk); address = i * 1535; data = i; wren = 1;
	end
	for (i = 0; i < 200000; i = i + 1) begin
		@(negedge clk);
		if (valid) begin
			if (q !== want) begin $display("FAILED: atom_spram, %h for %h", q, want); $fatal(1); end
			cmp = cmp + 1;
		end
		address = ($random(seed) & 127) * 1535; data = $random(seed); wren = ($random(seed) & 3) == 0;
		if (wren) wr = wr + 1;
	end
	if (wr < 1000) begin $display("FAILED: atom_spram, too few writes"); $fatal(1); end
	$display("PASSED: atom_spram, %0d reads, %0d writes", cmp, wr);
	$finish;
end
endmodule
