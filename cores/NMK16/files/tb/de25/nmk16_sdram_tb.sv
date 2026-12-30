// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv for the DE25 beside its DE10 text, the same requests on all four ports: acks and both words of the pair alike on every
// clock. The requests change between clocks, as clk_sys's do.
`timescale 1ps/1ps
module nmk16_sdram_tb #(
	parameter integer N = 1000,       // requests
	parameter integer PH = 7292,      // SDRAM_CLK behind the controller's clock
	parameter integer DC = 100,       // the clock's way to the chip
	parameter integer DI = 1500,      // a read word's way back into the pad register
	parameter integer CS = 0,         // commands and write data later than the clock pin
	parameter integer SEED = 1
);
localparam integer T = 10416;
reg clk = 0;
always #(T/2) clk = ~clk;
reg init = 1, init10 = 1;
always @(posedge clk) init10 <= init;                   // the DE25 takes the lock through two flops
reg  [24:1] addr [0:3];
reg  [15:0] din  [0:3];
reg         wrl [0:3], wrh [0:3], req [0:3];
wire        ack [0:3], ack10 [0:3];
wire [31:0] dout [0:3], dout10 [0:3];
wire [15:0] word [0:3], word10 [0:3];

wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire ql, qh, cs, we, ras, cas, cke;
wire [15:0] dq10; wire [12:0] a10; wire [1:0] ba10; wire ql10, qh10, cs10, we10, ras10, cas10, cke10;
`define P(D, W, S) .clk(clk), .prio_mode(2'd0), \
	.addr0(addr[0]), .wrl0(wrl[0]), .wrh0(wrh[0]), .din0(din[0]), .dout0(W[0]), .dout0_pair(D[0]), .req0(req[0]), .ack0(S[0]), \
	.addr1(addr[1]), .wrl1(wrl[1]), .wrh1(wrh[1]), .din1(din[1]), .dout1(W[1]), .dout1_pair(D[1]), .req1(req[1]), .ack1(S[1]), \
	.addr2(addr[2]), .wrl2(wrl[2]), .wrh2(wrh[2]), .din2(din[2]), .dout2(W[2]), .dout2_pair(D[2]), .req2(req[2]), .ack2(S[2]), \
	.addr3(addr[3]), .wrl3(wrl[3]), .wrh3(wrh[3]), .din3(din[3]), .dout3(W[3]), .dout3_pair(D[3]), .req3(req[3]), .ack3(S[3])
sdram #(.REFRESH_CYCLES(10'd740)) dut (.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ql), .SDRAM_DQMH(qh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras),
	.SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(cke), .ready(), .clk_sdram(1'b0), .init(init), `P(dout, word, ack));
sdram_de10 #(.REFRESH_CYCLES(10'd740)) ref10 (.SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(ql10), .SDRAM_DQMH(qh10), .SDRAM_BA(ba10), .SDRAM_nCS(cs10), .SDRAM_nWE(we10),
	.SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CLK(), .SDRAM_CKE(cke10), .ready(), .clk_sdram(1'b0), .init(init10), `P(dout10, word10, ack10));

// the DE25's chip: its clock DC after the pin, its pins CS after the registers, its word DI late at the FPGA
reg chip_clk = 0;  always @(clk) chip_clk <= #(PH + DC) clk;
reg [12:0] pa; reg [1:0] pba, pm; reg pcs, pwe, pras, pcas, pcke, poe; reg [15:0] pdq;
always @* begin pa <= #(CS) a; pba <= #(CS) ba; pm <= #(CS) {qh, ql}; pcs <= #(CS) cs; pwe <= #(CS) we; pras <= #(CS) ras; pcas <= #(CS) cas; pcke <= #(CS) cke;
	pdq <= #(CS) dq; poe <= #(CS) dut.sdram_dq_oe === 1'b1; end
wire [15:0] cq; wire cq_oe;
reg [15:0] back = 16'hzzzz;
always @(cq, cq_oe) back <= #(DI) cq_oe ? cq : 16'hzzzz;
assign dq = back;
nmk16_sdram_model #(.CL(3), .BL(1), .RB(6)) chip (.clk(chip_clk), .cke(pcke), .cs_n(pcs), .ras_n(pras), .cas_n(pcas), .we_n(pwe), .ba(pba), .a(pa), .dqm(pm),
	.dq_i(pdq), .dq_i_oe(poe), .dq_o(cq), .dq_o_oe(cq_oe));
// the DE10's chip: data only, half a clock behind
wire [15:0] cq10; wire cq_oe10; reg [15:0] back10 = 16'hzzzz;
always @(cq10, cq_oe10) back10 <= #(4000) cq_oe10 ? cq10 : 16'hzzzz;
assign dq10 = back10;
nmk16_sdram_model #(.CL(3), .BL(1), .STRICT(0), .RB(6), .TAC(5400)) chip10 (.clk(~clk), .cke(cke10), .cs_n(cs10), .ras_n(ras10), .cas_n(cas10), .we_n(we10), .ba(ba10), .a(a10),
	.dqm({qh10, ql10}), .dq_i(dq10), .dq_i_oe(ref10.sdram_dq_oe === 1'b1), .dq_o(cq10), .dq_o_oe(cq_oe10));

integer seed = SEED, sent = 0, done = 0, fails = 0, cmp = 0, p, w;
reg [15:0] shadow [0:(1<<17)-1];
reg        busy [0:3], isrd [0:3];
reg [31:0] want [0:3];
function [16:0] idx(input [24:1] x); idx = {x[24:23], x[15:1]}; endfunction
task automatic fail(input string s, input integer port); begin
	fails = fails + 1; if (fails <= 8) $display("FAIL %s, port %0d, at %0t", s, port, $time);
end endtask
initial begin
	for (p = 0; p < (1<<17); p = p + 1) shadow[p] = 0;
	for (p = 0; p < 4; p = p + 1) begin req[p] = 0; busy[p] = 0; addr[p] = 0; din[p] = 0; wrl[p] = 0; wrh[p] = 0; isrd[p] = 0; end
	repeat (40) @(posedge clk);
	init <= 0;
end
// each port keeps to its own columns, so that a pair's words are known
always @(negedge clk) if (!init) for (p = 0; p < 4; p = p + 1) begin
	if (busy[p] && ack[p] === req[p]) begin
		busy[p] = 0; done = done + 1;
		if (isrd[p] && dout[p] !== want[p]) fail("pair, DE25", p);
		if (isrd[p] && dout10[p] !== want[p]) fail("pair, DE10", p);
		if (isrd[p] && word[p] !== want[p][16*addr[p][1] +: 16]) fail("word, DE25", p);
	end
	if (!busy[p] && sent < N && ($urandom(seed) % 3) != 0) begin
		addr[p] = 0;
		addr[p][24:23] = $urandom(seed);
		addr[p][15:10] = $urandom(seed);
		addr[p][9:8] = p; addr[p][7:1] = $urandom(seed);
		din[p] = $urandom(seed);
		{wrh[p], wrl[p]} = (($urandom(seed) % 3) == 0) ? (($urandom(seed) % 3) + 1) : 2'b00;
		isrd[p] = !(wrl[p] | wrh[p]);
		for (w = 0; w < 2; w = w + 1) want[p][16*w +: 16] = shadow[{addr[p][24:23], addr[p][15:2], 1'd0} + w];
		if (wrl[p]) shadow[idx(addr[p])][7:0]  = din[p][7:0];
		if (wrh[p]) shadow[idx(addr[p])][15:8] = din[p][15:8];
		req[p] = ~req[p]; busy[p] = 1; sent = sent + 1;
	end
end
integer q;
always @(negedge clk) if (!init && done > 3) for (q = 0; q < 4; q = q + 1) begin
	cmp = cmp + 1;
	if (ack[q] !== ack10[q]) fail("ack differs", q);
	if (dout[q] !== dout10[q]) fail("pair differs", q);
end
initial begin
	wait (done >= N);
	repeat (2000) @(posedge clk);
	if (chip.refreshes < 8 + ($time - chip.t_mrd) / 7900000 || $time - chip.t_ref > 7812500) fail("the refreshes", 0);
	if (chip.reads < N / 3 || chip.writes < N / 8 || cmp < N) fail("too little ran", 0);
	if (fails == 0 && chip.errors == 0)
		$display("PASS nmk16_sdram_tb: %0d requests, %0d reads, %0d writes, %0d refreshes", done, chip.reads, chip.writes, chip.refreshes);
	else $display("FAIL nmk16_sdram_tb: %0d bench, %0d chip", fails, chip.errors);
	$finish;
end
initial begin #(64'd1000000000 + 64'd400000 * N); $display("FAIL nmk16_sdram_tb: timeout, %0d of %0d", done, N); $finish; end
endmodule
