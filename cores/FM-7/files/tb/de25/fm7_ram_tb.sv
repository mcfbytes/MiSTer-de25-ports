// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/fm7_ram.sh: the FM-7's RAM modules on the DE25 clock for clock against the DE10's, random traffic on 64 addresses.
`timescale 1ns/1ps

// what rtl/ram_quartus.v's altsyncram does on the DE10: rden low holds the first stage, a write gives its new data, then a register
module ram_quartus_de10(input [15:0] address, input clock, input [7:0] data, input rden, input wren, output reg [7:0] q);
reg [7:0] mem [0:65535];
reg [7:0] first;
always @(posedge clock) begin
	if (wren) mem[address] <= data;
	if (rden) first <= wren ? data : mem[address];
	q <= first;
end
endmodule

module fm7_ram_tb;

reg clk = 1'b0;
always #5 clk = ~clk;
integer n, bad = 0, seed = 7, held = 0, own = 0;
reg  [5:0] a, b;
reg  [7:0] da, db;
reg        we_a, we_b, rden, ce_n;
wire [7:0] m0, m1, r0, r1, p0a, p0b, p1a, p1b;
wire [59:0] w0, w1;

ram_quartus      m_a5  (.address({10'd0, a}), .clock(clk), .data(da), .rden(rden), .wren(we_a), .q(m1));
ram_quartus_de10 m_de10(.address({10'd0, a}), .clock(clk), .data(da), .rden(rden), .wren(we_a), .q(m0));

// SMEM.v never reads and writes in one clock: SRDQEn needs a read cycle, the write strobe a write cycle
wire rd_n = ~rden | we_a;
ram      #(.addr_width(11), .data_width(8)) s_a5  (.clk(clk), .addr({5'd0, a}), .din(da), .q(r1), .rd_n(rd_n), .wr_n(~we_a), .ce_n(ce_n));
ram_de10 #(.addr_width(11), .data_width(8)) s_de10(.clk(clk), .addr({5'd0, a}), .din(da), .q(r0), .rd_n(rd_n), .wr_n(~we_a), .ce_n(ce_n));

dpram      #(8,13) d_a5  (.clock(clk), .address_a({7'd0, a}), .data_a(da), .wren_a(we_a), .q_a(p1a), .address_b({7'd0, b}), .data_b(db), .wren_b(we_b), .q_b(p1b));
dpram_de10 #(8,13) d_de10(.clock(clk), .address_a({7'd0, a}), .data_a(da), .wren_a(we_a), .q_a(p0a), .address_b({7'd0, b}), .data_b(db), .wren_b(we_b), .q_b(p0b));
dpram      #(60,11) i_a5  (.clock(clk), .address_a({5'd0, a}), .data_a({7{da}} ^ 60'h5), .wren_a(we_a), .q_a(), .address_b({5'd0, b}), .data_b(60'd0), .wren_b(1'b0), .q_b(w1));
dpram_de10 #(60,11) i_de10(.clock(clk), .address_a({5'd0, a}), .data_a({7{da}} ^ 60'h5), .wren_a(we_a), .q_a(), .address_b({5'd0, b}), .data_b(60'd0), .wren_b(1'b0), .q_b(w0));

initial begin
	{we_a, we_b, rden, ce_n} = 4'b1010; b = 0; db = 0;
	for (n = 0; n < 40000; n = n + 1) begin
		@(negedge clk);
		if (n > 200) begin
			if (m1 !== m0) begin bad = bad + 1; if (bad < 9) $display("  %0d ram_quartus %h, DE10 %h", n, m1, m0); end
			if (r1 !== r0) begin bad = bad + 1; if (bad < 9) $display("  %0d ram %h, DE10 %h", n, r1, r0); end
			if ({p1a, p1b} !== {p0a, p0b}) begin bad = bad + 1; if (bad < 9) $display("  %0d dpram %h %h, DE10 %h %h", n, p1a, p1b, p0a, p0b); end
			if (w1 !== w0) begin bad = bad + 1; if (bad < 9) $display("  %0d dpram 60 bits %h, DE10 %h", n, w1, w0); end
		end
		a = n < 64 ? n[5:0] : $random(seed);
		da = $random(seed);
		we_a = n < 64 ? 1'b1 : ($random(seed) & 3) == 0;
		rden = n < 100 ? 1'b1 : $random(seed);
		ce_n = n < 100 ? 1'b0 : ($random(seed) & 7) == 0;
		// both ports on one address with a write is undefined on both boards, and no user does it
		b = $random(seed); if (b == a) b = b + 6'd1;
		db = $random(seed);
		we_b = n < 64 ? 1'b0 : ($random(seed) & 3) == 0;
		if (!rden) held = held + 1;
		if (rden & we_a) own = own + 1;
	end
	if (bad != 0 || held < 1000 || own < 1000) $display("FAIL fm7_ram: %0d differences, %0d held, %0d own writes", bad, held, own);
	else $display("PASS fm7_ram: 40000 clocks, %0d held, %0d own writes", held, own);
	$finish;
end

endmodule
