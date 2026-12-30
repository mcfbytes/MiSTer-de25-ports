// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/memory/sdram/sdram.sv for the DE25 beside its DE10 text, the same requests on all three ports: acks alike on every clock, and
// all 64 bits of a granule from the clock of the ack until the next access. The refresh interval differs (655 and 670 clocks), so
// in this bench the DE10 copy takes the DE25's; its other counts are upstream's.
`timescale 1ps/1ps
module psikyo_sdram_tb #(
	parameter integer N = 1000,       // requests
	parameter integer PH = 8600,      // SDRAM_CLK behind the controller's clock
	parameter integer DC = 100,       // the clock's way to the chip
	parameter integer DI = 1500,      // a read word's way back into the pad register
	parameter integer CS = 0,         // commands and write data later than the clock pin
	parameter integer SEED = 1
);
localparam integer T = 11640;
reg clk = 0;
always #(T/2) clk = ~clk;
reg init = 1;
reg  [24:1] addr [0:2];
reg  [15:0] din  [0:2];
reg         wrl [0:2], wrh [0:2], req [0:2];
wire        ack [0:2], ack10 [0:2];
wire [63:0] dout [0:2], dout10 [0:2];

wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire ql, qh, cs, we, ras, cas, cke;
wire [15:0] dq10; wire [12:0] a10; wire [1:0] ba10; wire ql10, qh10, cs10, we10, ras10, cas10, cke10;
`define P(D, S) .init(init), .clk(clk), \
	.addr0(addr[0]), .wrl0(wrl[0]), .wrh0(wrh[0]), .din0(din[0]), .dout0(D[0]), .req0(req[0]), .ack0(S[0]), \
	.addr1(addr[1]), .wrl1(wrl[1]), .wrh1(wrh[1]), .din1(din[1]), .dout1(D[1]), .req1(req[1]), .ack1(S[1]), \
	.addr2(addr[2]), .wrl2(wrl[2]), .wrh2(wrh[2]), .din2(din[2]), .dout2(D[2]), .req2(req[2]), .ack2(S[2])
sdram dut (.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ql), .SDRAM_DQMH(qh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras),
	.SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(cke), `P(dout, ack));
sdram_de10 ref10 (.SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(ql10), .SDRAM_DQMH(qh10), .SDRAM_BA(ba10), .SDRAM_nCS(cs10), .SDRAM_nWE(we10),
	.SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CLK(), .SDRAM_CKE(cke10), `P(dout10, ack10));

// the DE25's chip: its clock DC after the pin, its pins CS after the registers, its word DI late at the FPGA
reg chip_clk = 0;  always @(clk) chip_clk <= #(PH + DC) clk;
reg [12:0] pa; reg [1:0] pba, pm; reg pcs, pwe, pras, pcas, pcke, poe; reg [15:0] pdq;
always @* begin pa <= #(CS) a; pba <= #(CS) ba; pm <= #(CS) {qh, ql}; pcs <= #(CS) cs; pwe <= #(CS) we; pras <= #(CS) ras; pcas <= #(CS) cas; pcke <= #(CS) cke;
	pdq <= #(CS) dq; poe <= #(CS) dut.dq_oe === 1'b1; end
wire [15:0] cq; wire cq_oe;
reg [15:0] back = 16'hzzzz;
always @(cq, cq_oe) back <= #(DI) cq_oe ? cq : 16'hzzzz;
assign dq = back;
psikyo_sdram_model #(.RB(6)) chip (.clk(chip_clk), .cke(pcke), .cs_n(pcs), .ras_n(pras), .cas_n(pcas), .we_n(pwe), .ba(pba), .a(pa), .dqm(pm),
	.dq_i(pdq), .dq_i_oe(poe), .dq_o(cq), .dq_o_oe(cq_oe));
// the DE10's chip: data only, half a clock behind
wire [15:0] cq10; wire cq_oe10; reg [15:0] back10 = 16'hzzzz;
always @(cq10, cq_oe10) back10 <= #(4000) cq_oe10 ? cq10 : 16'hzzzz;
assign dq10 = back10;
psikyo_sdram_model #(.STRICT(0), .RB(6), .TAC(5400)) chip10 (.clk(~clk), .cke(cke10), .cs_n(cs10), .ras_n(ras10), .cas_n(cas10), .we_n(we10), .ba(ba10), .a(a10),
	.dqm({qh10, ql10}), .dq_i(dq10), .dq_i_oe(ref10.dq_oe === 1'b1), .dq_o(cq10), .dq_o_oe(cq_oe10));

integer seed = SEED, sent = 0, done = 0, fails = 0, cmp = 0, p, w;
reg [15:0] shadow [0:(1<<17)-1];
reg        busy [0:2], isrd [0:2];
reg [63:0] want [0:2];
function [16:0] idx(input [24:1] x); idx = {x[24:23], x[15:1]}; endfunction
task automatic fail(input string s, input integer port); begin
	fails = fails + 1; if (fails <= 8) $display("FAIL %s, port %0d, at %0t", s, port, $time);
end endtask
initial begin
	for (p = 0; p < (1<<17); p = p + 1) shadow[p] = 0;
	for (p = 0; p < 3; p = p + 1) begin req[p] = 0; busy[p] = 0; addr[p] = 0; din[p] = 0; wrl[p] = 0; wrh[p] = 0; isrd[p] = 0; end
	repeat (40) @(posedge clk);
	init <= 0;
end
// each port keeps to its own part of the columns, so that a granule's words are known
always @(negedge clk) if (!init) for (p = 0; p < 3; p = p + 1) begin
	if (busy[p] && ack[p] === req[p]) begin
		busy[p] = 0; done = done + 1;
		if (isrd[p] && dout[p] !== want[p]) fail("granule, DE25", p);
		if (isrd[p] && dout10[p] !== want[p]) fail("granule, DE10", p);
	end
	if (!busy[p] && sent < N && ($urandom(seed) % 3) != 0) begin
		addr[p] = 0;
		addr[p][24:23] = $urandom(seed);
		addr[p][15:10] = $urandom(seed);
		addr[p][9:8] = p; addr[p][7:3] = $urandom(seed);
		din[p] = $urandom(seed);
		{wrh[p], wrl[p]} = (($urandom(seed) % 3) == 0) ? (($urandom(seed) % 3) + 1) : 2'b00;
		isrd[p] = !(wrl[p] | wrh[p]);
		if (!isrd[p]) addr[p][2:1] = $urandom(seed);
		for (w = 0; w < 4; w = w + 1) want[p][16*w +: 16] = shadow[{addr[p][24:23], addr[p][15:3], 2'd0} + w];
		if (wrl[p]) shadow[idx(addr[p])][7:0]  = din[p][7:0];
		if (wrh[p]) shadow[idx(addr[p])][15:8] = din[p][15:8];
		req[p] = ~req[p]; busy[p] = 1; sent = sent + 1;
	end
end
// the shared bus is held after a read's ack while the next access has not reached its first word (5 clocks)
reg [2:0] aq = 0; integer q, held = 99;
always @(negedge clk) begin
	held = held + 1;
	for (q = 0; q < 3; q = q + 1) begin
		if (!init && done > 0 && ack[q] !== ack10[q]) fail("ack differs", q);
		if (ack[q] !== aq[q]) begin held = isrd[q] ? 0 : 99; aq[q] = ack[q]; end
	end
	if (held < 6) begin cmp = cmp + 1; if (dout[0] !== dout10[0]) fail("held granule differs", 0); end
end
initial begin
	wait (done >= N);
	repeat (2000) @(posedge clk);
	if (chip.reads < N / 3 || chip.writes < N / 8 || cmp < N) fail("too little ran", 0);
	if (fails == 0 && chip.errors == 0)
		$display("PASS psikyo_sdram_tb: %0d requests, %0d reads, %0d writes, %0d refreshes", done, chip.reads, chip.writes, chip.refreshes);
	else $display("FAIL psikyo_sdram_tb: %0d bench, %0d chip", fails, chip.errors);
	$finish;
end
initial begin #(64'd1000000000 + 64'd400000 * N); $display("FAIL psikyo_sdram_tb: timeout, %0d of %0d", done, N); $finish; end
endmodule
