// SPDX-License-Identifier: GPL-3.0-or-later
// The MCR3 cores' rtl/sdram.sv for both boards, each with its chip, driven as the top drives it: a download (each byte a write on
// both ports), then a CPU's reads on port 1 at random times and a sprite read every 8 clk_sys on port 2, with pauses.
// A sprite's words must be there when the sprite machine takes them, 8 clk_sys after the address. For port 1 the bench measures
// the longest wait, which must be shorter than the DE10 text's: refreshes come more often here, but not before a waiting port 1.
`timescale 1ps/1ps
module mcr3_sdram_tb;
parameter integer PH = 4750, CP = 6500, DC = 0, R = 200, CO = 0, N = 4000, READS = 20000, BYTE_GAP = 8;

reg clk = 0, sys = 0;               // 80 MHz, and 40 MHz from the same edges
always begin #6250 clk = 1; sys = !sys; #6250 clk = 0; end
reg clk_pin = 0;
always @(clk) clk_pin <= #(PH) clk;   // the DE25's SDRAM clock; a transport delay, for any phase
reg clk_cap = 0;
always @(clk) clk_cap <= #(CP) clk;   // the read data's

reg         init_n = 0, req = 0, down = 0;
reg  [23:1] p1_a = 0, p2_a = 0, c1 = 23'h7ff, c2 = 23'h7ff;
reg  [23:2] sp = 22'h3ff;
reg   [1:0] p1_ds = 0, p2_ds = 0;
reg  [15:0] din = 0;

wire [15:0] dq, dq10;
wire  [1:0] ba, ba10;
wire        cke, cs, ras, cas, we, dqml, dqmh, ck, cke10, cs10, ras10, cas10, we10, dqml10, dqmh10;
wire [12:0] a, a10;
wire [15:0] q1, q2, q1_10, q2_10;
wire [31:0] sq, sq10;
`define USER .init_n(init_n), .clk(clk), .port1_req(req), .port1_ack(), .port1_we(down), .port1_a(p1_a), .port1_ds(p1_ds), .port1_d(din), .port1_q(), \
	.cpu1_addr(c1), .cpu2_addr(c2), .cpu3_addr(23'd0), .cpu3_q(), .port2_req(req), .port2_ack(), .port2_we(down), .port2_a(p2_a), .port2_ds(p2_ds), \
	.port2_d(din), .port2_q(), .sp_addr(sp)

sdram u (`USER, .cpu1_q(q1), .cpu2_q(q2), .sp_q(sq), .CLK_PIN(clk_pin), .CLK_CAP(clk_cap), .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh),
	.SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CKE(cke), .SDRAM_CLK(ck));

// the command and the data leave CO later than the clock pin does
wire #(CO) cs_d = cs, ras_d = ras, cas_d = cas, we_d = we, dqml_d = dqml, dqmh_d = dqmh, oe_d = u.dq_oe;
wire [1:0] #(CO) ba_d = ba;
wire [12:0] #(CO) a_d = a;
wire [15:0] #(CO) out_d = u.dq_out;
wire [15:0] cq;
wire        cq_oe;
mcr3_sdram_model #(.DC(DC), .DI(R)) chip (.clk_pin(ck), .cke(cke), .cs_n(cs_d), .ras_n(ras_d), .cas_n(cas_d), .we_n(we_d), .ba(ba_d), .a(a_d),
	.dqm({dqmh_d, dqml_d}), .dq_i(out_d), .dq_i_oe(oe_d), .dq_o(cq), .dq_o_oe(cq_oe));
assign dq = cq_oe ? cq : 16'bZ;

// the DE10's text on a chip clocked half a period after it, data only
wire ck10_i;
assign ck10_i = !clk;
wire [15:0] cq10;
wire        cq10_oe;
sdram_de10 v (`USER, .cpu1_q(q1_10), .cpu2_q(q2_10), .sp_q(sq10), .SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(dqml10), .SDRAM_DQMH(dqmh10),
	.SDRAM_BA(ba10), .SDRAM_nCS(cs10), .SDRAM_nWE(we10), .SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CKE(cke10), .SDRAM_CLK());
mcr3_sdram_model #(.STRICT(0), .TAC(5400), .TOH(2700), .DI(5000)) chip10 (.clk_pin(ck10_i), .cke(cke10), .cs_n(cs10), .ras_n(ras10), .cas_n(cas10),
	.we_n(we10), .ba(ba10), .a(a10), .dqm({dqmh10, dqml10}), .dq_i(dq10), .dq_i_oe(we10 === 1'b0), .dq_o(cq10), .dq_o_oe(cq10_oe));
assign dq10 = cq10_oe ? cq10 : 16'bZ;

function [7:0] byt(input integer p); byt = (p * 32'h9E3779B1) >> 13 ^ p; endfunction
// port 1: byte p at p. Port 2: four quarters side by side, as the tops do
localparam integer Q = N / 4;
function [31:0] spw(input integer p); spw = {byt(p + 3 * Q), byt(p + 2 * Q), byt(p + Q), byt(p)}; endfunction

integer p, bad = 0, bad10 = 0, late1 = 0, late10 = 0, sp_n = 0, cp_n = 0, sp_p;
integer w1, w10, seen1, seen10;
reg run = 0;
wire [15:0] want1 = {byt({c1[11:1], 1'b1}), byt({c1[11:1], 1'b0})};
// sprites: a new address every 8 clk_sys, 25 of 32 times; the words are taken on the eighth edge after it
reg sp_chk = 0;
always begin
	repeat (8) @(posedge sys);
	if (run) begin
		if (sp_chk) begin
			sp_n = sp_n + 1;
			if (sq !== spw(sp)) begin bad = bad + 1; if (bad <= 5) $display("FAIL sprite word %0d: %h for %h", sp, sq, spw(sp)); end
			if (sq10 !== spw(sp)) bad10 = bad10 + 1;
		end
		sp_chk = 1;
		if ($urandom_range(31) < 25) sp <= $urandom_range(Q - 1);
	end
end

initial begin
	#1;
	repeat (8) @(posedge sys); init_n <= 1;
	#(240_000_000);
	// download: a byte every BYTE_GAP clk_sys, a request on both ports for each, as the top forms it
	down <= 1; c1 <= 23'h7fff; sp <= 22'h7fff;
	repeat (40) @(posedge sys);
	for (p = 0; p < N; p = p + 1) begin
		p1_a <= p >> 1; p1_ds <= {p[0], ~p[0]};
		p2_a <= (p % Q) * 2 + (p / Q) / 2; p2_ds <= (((p / Q) & 1) != 0) ? 2'b10 : 2'b01;
		din <= {2{byt(p)}};
		@(posedge sys) req <= ~req;
		repeat (BYTE_GAP - 1) @(posedge sys);
	end
	repeat (100) @(posedge sys);
	down <= 0; repeat (40) @(posedge sys);
	run = 1;
	for (p = 0; p < READS; p = p + 1) begin
		repeat ($urandom_range(30)) @(posedge sys);
		c1 <= (c1 + 1 + $urandom_range(N / 2 - 3)) % (N / 2);
		@(posedge sys); #1;
		// the wait, in clk, until the word is there and stays
		w1 = 0; w10 = 0; seen1 = 0; seen10 = 0;
		for (seen1 = 0; seen1 < 40; seen1 = seen1 + 1) begin
			if (q1 !== want1) w1 = seen1 + 1;
			if (q1_10 !== want1) w10 = seen1 + 1;
			@(posedge clk); #1;
		end
		cp_n = cp_n + 1;
		if (w1 >= 40) begin bad = bad + 1; if (bad <= 5) $display("FAIL port 1 word %h: %h for %h", c1, q1, want1); end
		if (w10 >= 40) bad10 = bad10 + 1;
		if (w1 > late1) late1 = w1;
		if (w10 > late10) late10 = w10;
		@(posedge sys);
	end
	$display("port 1 reads %0d, longest wait %0d clk (DE10 text %0d); sprite reads %0d; writes %0d; refreshes %0d, at most %0d ns apart",
		cp_n, late1, late10, sp_n, chip.writes, chip.refreshes, chip.ref_max / 1000);
	$display("chip faults %0d, wrong words %0d, DE10 text wrong words %0d", chip.errors, bad, bad10);
	if (chip.errors == 0 && bad == 0 && bad10 == 0 && late1 <= late10 - (READS >= 3000 ? 1 : 0) && chip.writes == 2 * N && chip.refreshes > 20 && sp_n > 1000) $display("PASS");
	else $display("FAIL");
	$finish;
end
endmodule
