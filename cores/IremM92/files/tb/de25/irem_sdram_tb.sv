// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv for both boards, each with its chip, under random requests on the three channels. Every word must be the one
// written (or preloaded). The request-to-ready times of both texts are printed.
`timescale 1ps/1ps
module irem_sdram_tb;
parameter integer PH = 5208, R = 3900, CO = 0, DC = 0, N = 6000, GAP = 48;
localparam integer HALF = 4166;

reg clk = 0;
always #(HALF) clk = !clk;
reg clk_pin = 0;
always @(clk) clk_pin <= #(PH) clk;   // the DE25's SDRAM clock; a transport delay, for any phase
reg init = 1;
// the sprite engine's refresh request: now and then
reg refr = 0;
always @(posedge clk) refr <= $urandom % 64 == 0;

`define CHANNELS(S) \
reg         req1``S = 0, req2``S = 0, req3``S = 0, req4``S = 0, rnw``S = 1; \
reg  [26:1] a1``S = 0, a2``S = 0, a3``S = 0, a4``S = 0; \
reg  [15:0] din``S = 0; \
reg   [1:0] be``S = 3; \
wire [31:0] d1``S; \
wire [63:0] d2``S, d3``S, d4``S; \
wire [15:0] dq``S, a``S, cq``S; \
wire  [1:0] ba``S; \
wire        rdy1``S, rdy2``S, rdy3``S, rdy4``S, cke``S, cs``S, ras``S, cas``S, we``S, ml``S, mh``S, cq_oe``S, ck``S;

`CHANNELS(x)
`CHANNELS(y)

sdram u (.init(init), .clk(clk), .CLK_PIN(clk_pin), .doRefresh(refr), .SDRAM_DQ(dqx), .SDRAM_A(ax[12:0]), .SDRAM_DQML(mlx), .SDRAM_DQMH(mhx),
	.SDRAM_BA(bax), .SDRAM_nCS(csx), .SDRAM_nWE(wex), .SDRAM_nRAS(rasx), .SDRAM_nCAS(casx), .SDRAM_CKE(ckex), .SDRAM_CLK(ckx),
	.ch1_addr(a1x), .ch1_dout(d1x), .ch1_req(req1x), .ch1_ready(rdy1x), .ch2_addr(a2x), .ch2_dout(d2x), .ch2_req(req2x), .ch2_ready(rdy2x),
	.ch3_addr(a3x), .ch3_dout(d3x), .ch3_din(dinx), .ch3_be(bex), .ch3_req(req3x), .ch3_rnw(rnwx), .ch3_ready(rdy3x), .ch4_addr(a4x), .ch4_dout(d4x), .ch4_req(req4x), .ch4_ready(rdy4x));
sdram_de10 v (.init(init), .clk(clk), .doRefresh(refr), .SDRAM_DQ(dqy), .SDRAM_A(ay[12:0]), .SDRAM_DQML(mly), .SDRAM_DQMH(mhy),
	.SDRAM_BA(bay), .SDRAM_nCS(csy), .SDRAM_nWE(wey), .SDRAM_nRAS(rasy), .SDRAM_nCAS(casy), .SDRAM_CKE(ckey), .SDRAM_CLK(),
	.ch1_addr(a1y), .ch1_dout(d1y), .ch1_req(req1y), .ch1_ready(rdy1y), .ch2_addr(a2y), .ch2_dout(d2y), .ch2_req(req2y), .ch2_ready(rdy2y),
	.ch3_addr(a3y), .ch3_dout(d3y), .ch3_din(diny), .ch3_be(bey), .ch3_req(req3y), .ch3_rnw(rnwy), .ch3_ready(rdy3y), .ch4_addr(a4y), .ch4_dout(d4y), .ch4_req(req4y), .ch4_ready(rdy4y));

// the command leaves CO later than the clock pin does
wire #(CO) cs_d = csx, ras_d = rasx, cas_d = casx, we_d = wex, ml_d = mlx, mh_d = mhx;
wire [1:0] #(CO) ba_d = bax;
wire [12:0] #(CO) a_d = ax[12:0];
// the sprite engine's refresh request: now and then
// two chips on one bus: the second selected by the inverse of nCS
wire [15:0] cq2;
wire        cq2_oe;
irem_sdram_model #(.DC(DC), .DI(R - DC)) chip (.clk_pin(ckx), .cke(ckex), .cs_n(cs_d), .ras_n(ras_d), .cas_n(cas_d), .we_n(we_d), .ba(ba_d), .a(a_d),
	.dqm({mh_d, ml_d}), .dq_i(dqx), .dq_i_oe(u.dq_oe), .dq_o(cqx), .dq_o_oe(cq_oex));
irem_sdram_model #(.DC(DC), .DI(R - DC)) chip2 (.clk_pin(ckx), .cke(ckex), .cs_n(~cs_d), .ras_n(ras_d), .cas_n(cas_d), .we_n(we_d), .ba(ba_d), .a(a_d),
	.dqm({mh_d, ml_d}), .dq_i(dqx), .dq_i_oe(u.dq_oe), .dq_o(cq2), .dq_o_oe(cq2_oe));
assign dqx = cq_oex ? cqx : 16'bZ;
assign dqx = cq2_oe ? cq2 : 16'bZ;

// the DE10's text on a chip clocked half a period after it, data only: its request-to-ready times
irem_sdram_model #(.STRICT(0), .TOH(2700), .DI(3000)) chip10 (.clk_pin(!clk), .cke(ckey), .cs_n(csy), .ras_n(rasy), .cas_n(casy),
	.we_n(wey), .ba(bay), .a(ay[12:0]), .dqm({mhy, mly}), .dq_i(dqy), .dq_i_oe(v.dq10_oe), .dq_o(cqy), .dq_o_oe(cq_oey));
assign dqy = cq_oey ? cqy : 16'bZ;

function [15:0] pat(input integer i); pat = (i * 16'h9E37) ^ (i >> 7) ^ 16'h5AC3; endfunction
// the model's index {bank, row[12], row[5:0], column} as the controller's word address
function [26:1] wa(input [17:0] i); wa = {1'b0, i[17:16], i[15], 6'd0, i[14:9], i[8:0]}; endfunction

integer i;
reg [15:0] ex [0:(1<<18)-1], ey [0:(1<<18)-1];
initial for (i = 0; i < (1<<18); i = i + 1) begin chip.mem[i] = pat(i); chip10.mem[i] = pat(i); ex[i] = pat(i); ey[i] = pat(i); end

integer bad = 0, bad10 = 0;
integer n [0:7], sum [0:7], mx [0:7];
initial for (i = 0; i < 8; i = i + 1) begin n[i] = 0; sum[i] = 0; mx[i] = 0; end
task automatic took(input integer k, input integer c); begin n[k] = n[k] + 1; sum[k] = sum[k] + c; if (c > mx[k]) mx[k] = c; end endtask

// channel 1 reads the upper half of the space, channel 2 the next quarter, channel 3 reads and writes the lowest
`define DRIVE(S, K, E, BAD) \
initial begin : g1``S integer m, c; reg [17:0] x; \
	wait (!init); #(140_000_000); \
	for (m = 0; m < N; m = m + 1) begin \
		repeat (1 + $urandom % GAP) @(posedge clk); \
		x = {1'b1, 17'($urandom)} & ~18'd1; a1``S <= wa(x); req1``S <= 1; c = 0; @(posedge clk) req1``S <= 0; \
		while (!rdy1``S && c < 2000) begin @(posedge clk); c = c + 1; end \
		took(K, c); @(negedge clk); \
		if (d1``S !== {E[x+1], E[x]}) begin BAD = BAD + 1; if (BAD <= 4) $display("FAIL K%0d ch1 %h: %h for %h%h", K, x, d1``S, E[x+1], E[x]); end \
	end \
	done = done + 1; \
end \
initial begin : g2``S integer m, c; reg [17:0] x; \
	wait (!init); #(140_000_000); \
	for (m = 0; m < N; m = m + 1) begin \
		repeat (1 + $urandom % GAP) @(posedge clk); \
		x = {2'b01, 16'($urandom)} & ~18'd3; a2``S <= wa(x); req2``S <= 1; c = 0; @(posedge clk) req2``S <= 0; \
		while (!rdy2``S && c < 2000) begin @(posedge clk); c = c + 1; end \
		took(K+1, c); @(negedge clk); \
		if (d2``S !== {E[x+3], E[x+2], E[x+1], E[x]}) begin BAD = BAD + 1; if (BAD <= 4) $display("FAIL K%0d ch2 %h: %h", K, x, d2``S); end \
	end \
	done = done + 1; \
end \
initial begin : g3``S integer m, c; reg [17:0] x; reg w; reg [15:0] val; reg [1:0] b; \
	wait (!init); #(140_000_000); \
	for (m = 0; m < N; m = m + 1) begin \
		repeat (1 + $urandom % GAP) @(posedge clk); \
		w = $urandom; x = {2'b00, 4'd0, 12'($urandom)}; if (!w) x = x & ~18'd3; val = $urandom; b = 1 + $urandom % 3; \
		a3``S <= wa(x); din``S <= val; be``S <= b; rnw``S <= !w; @(posedge clk); req3``S <= 1; c = 0; @(posedge clk) req3``S <= 0; \
		while (!rdy3``S && c < 2000) begin @(posedge clk); c = c + 1; end \
		took(K+2, c); @(negedge clk); \
		if (w) begin if (b[0]) E[x][7:0] = val[7:0]; if (b[1]) E[x][15:8] = val[15:8]; end \
		else if (d3``S !== {E[x+3], E[x+2], E[x+1], E[x]}) begin BAD = BAD + 1; if (BAD <= 4) $display("FAIL K%0d ch3 %h: %h", K, x, d3``S); end \
	end \
	done = done + 1; \
end \
initial begin : g4``S integer m, c; reg [17:0] x; \
	wait (!init); #(140_000_000); \
	for (m = 0; m < N; m = m + 1) begin \
		repeat (1 + $urandom % GAP) @(posedge clk); \
		x = {2'b01, 16'($urandom)} & ~18'd3; a4``S <= wa(x); req4``S <= 1; c = 0; @(posedge clk) req4``S <= 0; \
		while (!rdy4``S && c < 2000) begin @(posedge clk); c = c + 1; end \
		took(K+3, c); @(negedge clk); \
		if (d4``S !== {E[x+3], E[x+2], E[x+1], E[x]}) begin BAD = BAD + 1; if (BAD <= 4) $display("FAIL K%0d ch4 %h: %h", K, x, d4``S); end \
	end \
	done = done + 1; \
end

integer done = 0;
`DRIVE(x, 0, ex, bad)
`DRIVE(y, 4, ey, bad10)

initial begin
	repeat (20) @(posedge clk); init <= 0;
	wait (done == 8);
	for (i = 0; i < 8; i = i + 1) $display("%s ch%0d: %0d requests, clocks to ready: mean %0d.%02d, most %0d", i < 4 ? "DE25" : "DE10", i % 4 + 1, n[i], sum[i] / n[i], (sum[i] * 100 / n[i]) % 100, mx[i]);
	$display("reads %0d writes %0d refreshes %0d in %0t ps, chip faults %0d, wrong words %0d, DE10 text %0d", chip.reads, chip.writes, chip.refreshes, $time, chip.errors + chip2.errors, bad, bad10);
	if (chip.errors + chip2.errors == 0 && bad == 0 && bad10 == 0 && chip.reads > 3 * N && chip.writes > N / 3) $display("PASS");
	else $display("FAIL");
	$finish;
end
initial begin #(3_000_000_000) $display("FAIL the run did not end"); $finish; end
endmodule
