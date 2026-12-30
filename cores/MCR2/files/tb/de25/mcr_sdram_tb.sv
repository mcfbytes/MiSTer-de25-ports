// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv for both boards, each with its chip, driven as the top drives it: a picture download, then a read every
// pixel at 10 MHz or 20 MHz. A word of each pixel must be the loaded one when the next pixel takes it.
`timescale 1ps/1ps
module mcr_sdram_tb;
parameter integer PH = 4750, CP = 6500, DC = 0, R = 200, CO = 0, HIRES = 1, PIX = 6000, BYTE_GAP = 8;

reg clk = 0, sys = 0;               // 80 MHz, and 40 MHz from the same edges
always begin #6250 clk = 1; sys = !sys; #6250 clk = 0; end
reg clk_pin = 0;
always @(clk) clk_pin <= #(PH) clk;   // the DE25's SDRAM clock; a transport delay, for any phase
reg clk_cap = 0;
always @(clk) clk_cap <= #(CP) clk;   // the read data's

reg         init = 1, req = 0, rnw = 1;
reg  [24:1] addr = 0;
reg  [15:0] din = 0;

wire [15:0] dq, dq10, a_o, a10_o;
wire  [1:0] ba, ba10;
wire        cke, cs, ras, cas, we, dqml, dqmh, ck, cke10, cs10, ras10, cas10, we10, dqml10, dqmh10, ck10;
wire [31:0] dout, dout10;
wire [12:0] a, a10;

sdram u (.init(init), .clk(clk), .CLK_PIN(clk_pin), .CLK_CAP(clk_cap), .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh),
	.SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CKE(cke), .SDRAM_CLK(ck),
	.ch1_addr(addr), .ch1_dout(dout), .ch1_din(din), .ch1_req(req), .ch1_rnw(rnw));

// the command leaves CO after its register's clock, the clock pin DC after its own
wire #(CO) cs_d = cs, ras_d = ras, cas_d = cas, we_d = we, dqml_d = dqml, dqmh_d = dqmh;
wire [1:0] #(CO) ba_d = ba;
wire [12:0] #(CO) a_d = a;
wire [15:0] cq;
wire        cq_oe;
mcr_sdram_model #(.DC(DC), .DI(R)) chip (.clk_pin(ck), .cke(cke), .cs_n(cs_d), .ras_n(ras_d), .cas_n(cas_d), .we_n(we_d), .ba(ba_d), .a(a_d),
	.dqm({dqmh_d, dqml_d}), .dq_i(dq), .dq_i_oe(u.dq_oe), .dq_o(cq), .dq_o_oe(cq_oe));
assign dq = cq_oe ? cq : 16'bZ;

// the DE10's text on a chip clocked half a period after it, data only: what the picture logic is given there
wire ck10_i;
assign ck10_i = !clk;
wire [15:0] cq10;
wire        cq10_oe;
sdram_de10 v (.init(init), .clk(clk), .SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(dqml10), .SDRAM_DQMH(dqmh10),
	.SDRAM_BA(ba10), .SDRAM_nCS(cs10), .SDRAM_nWE(we10), .SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CKE(cke10), .SDRAM_CLK(),
	.ch1_addr(addr), .ch1_dout(dout10), .ch1_din(din), .ch1_req(req), .ch1_rnw(rnw));
mcr_sdram_model #(.STRICT(0), .TAC(5400), .TOH(2700), .DI(5000)) chip10 (.clk_pin(ck10_i), .cke(cke10), .cs_n(cs10), .ras_n(ras10), .cas_n(cas10),
	.we_n(we10), .ba(ba10), .a(a10), .dqm({dqmh10, dqml10}), .dq_i(dq10), .dq_i_oe(we10 === 1'b0), .dq_o(cq10), .dq_o_oe(cq10_oe));
assign dq10 = cq10_oe ? cq10 : 16'bZ;

function [31:0] word(input integer p); word = (p * 32'h9E3779B1) ^ 32'h5A5A00FF ^ p; endfunction

integer p, bad = 0, bad10 = 0, differ = 0, gap;
reg compare = 0;
always @(negedge clk) if (compare && dout !== dout10) begin differ = differ + 1; if (differ <= 3) $display("FAIL differ: %h, DE10 text %h", dout, dout10); end
task automatic check(input integer q); begin
	#(106_250);
	if (dout !== word(q)) begin bad = bad + 1; if (bad <= 5) $display("FAIL word %0d: %h for %h", q, dout, word(q)); end
	if (dout10 !== word(q)) bad10 = bad10 + 1;
end endtask

initial begin
	repeat (8) @(posedge sys); init <= 0;
	#(230_000_000);
	// download: a byte every BYTE_GAP clk_sys, a write at every second byte, as the top forms it
	for (p = 0; p < PIX * 2; p = p + 1) begin
		repeat (2 * BYTE_GAP - 1) @(posedge sys);
		addr <= p; din <= p[0] ? word(p / 2) >> 16 : word(p / 2); rnw <= 0; req <= 1;
		@(posedge sys) req <= 0;
	end
	repeat (40) @(posedge sys);
	rnw <= 1;
	gap = HIRES != 0 ? 2 : 4;
	// two frames of requests. Each word is checked 106 ns after its request, when both halves are in; the picture logic
	// takes pic_data on a later pixel edge, at both boards' same clock (compared below at every clock)
	compare = 1;
	for (p = 0; p < PIX * 2; p = p + 1) begin
		@(posedge sys);
		addr <= 2 * (p % PIX); req <= 1;
		fork check(p % PIX); join_none
		@(posedge sys) req <= 0;
		repeat (gap - 2) @(posedge sys);
	end
	repeat (20) @(posedge sys);
	$display("reads %0d writes %0d, chip faults %0d, wrong words %0d, DE10 text wrong words %0d, clocks unlike %0d", chip.reads, chip.writes, chip.errors, bad, bad10, differ);
	if (chip.errors == 0 && bad == 0 && bad10 == 0 && differ == 0 && chip.reads >= PIX * 2 && chip.writes == PIX * 2) $display("PASS");
	else $display("FAIL");
	$finish;
end
endmodule
