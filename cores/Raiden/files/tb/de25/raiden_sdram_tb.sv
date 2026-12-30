// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv for the DE25 beside its DE10 text, the same requests on all four ports: acks and read words alike on every clock.
`timescale 1ps/1ps
module raiden_sdram_tb #(
	parameter integer N = 1000,       // requests
	parameter integer PH = 11000,     // SDRAM_CLK behind the controller's clock
	parameter integer DC = 100,       // the clock's way to the chip
	parameter integer DI = 100,       // a read word's way back into the pad register
	parameter integer CS = 0,         // commands and write data later than the clock pin
	parameter integer SEED = 1
);
localparam integer T = 12500;
reg clk = 0;
always #(T/2) clk = ~clk;
reg init = 1;

reg  [24:1] addr [0:3];
reg  [15:0] din  [0:3];
reg         wrl [0:3], wrh [0:3];
reg         req [0:3];
wire        ack [0:3], ack10 [0:3];
wire [15:0] dout [0:3], dout10 [0:3];
wire        ready, ready10;

// DE25
wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire ql, qh, cs, we, ras, cas, cke, sclk_pin;
reg clk_sd = 0;  always @(clk) clk_sd <= #(PH) clk;
// DE10
wire [15:0] dq10; wire [12:0] a10; wire [1:0] ba10; wire ql10, qh10, cs10, we10, ras10, cas10, cke10, sclk10;

sdram dut (.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ql), .SDRAM_DQMH(qh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras),
	.SDRAM_nCAS(cas), .SDRAM_CLK(sclk_pin), .clk_sdram(clk_sd), .SDRAM_CKE(cke), .ready(ready), .init(init), .clk(clk), .prio_mode(2'd2),
	.addr0(addr[0]), .wrl0(wrl[0]), .wrh0(wrh[0]), .din0(din[0]), .dout0(dout[0]), .req0(req[0]), .ack0(ack[0]),
	.addr1(addr[1]), .wrl1(wrl[1]), .wrh1(wrh[1]), .din1(din[1]), .dout1(dout[1]), .req1(req[1]), .ack1(ack[1]),
	.addr2(addr[2]), .wrl2(wrl[2]), .wrh2(wrh[2]), .din2(din[2]), .dout2(dout[2]), .req2(req[2]), .ack2(ack[2]),
	.addr3(addr[3]), .wrl3(wrl[3]), .wrh3(wrh[3]), .din3(din[3]), .dout3(dout[3]), .req3(req[3]), .ack3(ack[3]));
sdram_de10 ref10 (.SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(ql10), .SDRAM_DQMH(qh10), .SDRAM_BA(ba10), .SDRAM_nCS(cs10), .SDRAM_nWE(we10),
	.SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CLK(sclk10), .SDRAM_CKE(cke10), .ready(ready10), .init(init), .clk(clk), .prio_mode(2'd2),
	.addr0(addr[0]), .wrl0(wrl[0]), .wrh0(wrh[0]), .din0(din[0]), .dout0(dout10[0]), .req0(req[0]), .ack0(ack10[0]),
	.addr1(addr[1]), .wrl1(wrl[1]), .wrh1(wrh[1]), .din1(din[1]), .dout1(dout10[1]), .req1(req[1]), .ack1(ack10[1]),
	.addr2(addr[2]), .wrl2(wrl[2]), .wrh2(wrh[2]), .din2(din[2]), .dout2(dout10[2]), .req2(req[2]), .ack2(ack10[2]),
	.addr3(addr[3]), .wrl3(wrl[3]), .wrh3(wrh[3]), .din3(din[3]), .dout3(dout10[3]), .req3(req[3]), .ack3(ack10[3]));

// the DE25 chip: its clock DC after the pin, its pins CS after the registers, its word DI late at the FPGA
reg chip_clk = 0;  always @(sclk_pin) chip_clk <= #(DC) sclk_pin;
reg [12:0] pa; reg [1:0] pba, pm; reg pcs, pwe, pras, pcas, pcke; reg [15:0] pdq;
always @* begin pa <= #(CS) a; pba <= #(CS) ba; pm <= #(CS) {qh, ql}; pcs <= #(CS) cs; pwe <= #(CS) we; pras <= #(CS) ras; pcas <= #(CS) cas; pcke <= #(CS) cke; pdq <= #(CS) dq; end
wire [15:0] cq; wire cq_oe;
reg [15:0] back = 16'hzzzz;
always @(cq, cq_oe) back <= #(DI) cq_oe ? cq : 16'hzzzz;
assign dq = back;
raiden_sdram_model chip (.clk(chip_clk), .cke(pcke), .cs_n(pcs), .ras_n(pras), .cas_n(pcas), .we_n(pwe), .ba(pba), .a(pa), .dqm(pm), .dq_i(pdq), .dq_o(cq), .dq_o_oe(cq_oe));
// the DE10 chip: not strict, with a way long enough for its half-period clock
wire [15:0] cq10; wire cq_oe10;
reg [15:0] back10 = 16'hzzzz;
always @(cq10, cq_oe10) back10 <= #(4500) cq_oe10 ? cq10 : 16'hzzzz;
assign dq10 = back10;
raiden_sdram_model #(.STRICT(0)) chip10 (.clk(sclk10), .cke(cke10), .cs_n(cs10), .ras_n(ras10), .cas_n(cas10), .we_n(we10), .ba(ba10), .a(a10), .dqm({qh10, ql10}), .dq_i(dq10), .dq_o(cq10), .dq_o_oe(cq_oe10));

integer seed = SEED, sent = 0, done = 0, fails = 0, cmp = 0, p;
reg [15:0] shadow [0:(1<<19)-1];
reg        busy [0:3], isrd [0:3], held [0:3], last [0:3];
reg [15:0] want [0:3];
function [18:0] idx(input [24:1] x); idx = {x[24:23], x[8:1], x[22:14]}; endfunction
task fail(input [8*32:1] s, input integer port); begin
	fails = fails + 1; if (fails <= 8) $display("FAIL %0s, port %0d, at %0t", s, port, $time);
end endtask

initial begin
	for (p = 0; p < (1<<19); p = p + 1) shadow[p] = 0;
	for (p = 0; p < 4; p = p + 1) begin req[p] = 0; busy[p] = 0; held[p] = 0; last[p] = 0; addr[p] = 0; din[p] = 0; wrl[p] = 0; wrh[p] = 0; end
	repeat (4) @(posedge clk);
	init <= 0;
end

// port p keeps to its own rows' quarter of the columns, so that a read's expected word is known
always @(negedge clk) if (!init) begin
	if (ready !== ready10) fail("ready differs", 0);
	for (p = 0; p < 4; p = p + 1) begin
		if (ack[p] !== ack10[p]) fail("ack differs", p);
		if (busy[p] && ack[p] == req[p]) begin
			busy[p] = 0; done = done + 1; held[p] = isrd[p];
			if (isrd[p] && dout[p] !== want[p]) fail("read word, DE25", p);
			if (isrd[p] && dout10[p] !== want[p]) fail("read word, DE10", p);
		end
		// all four dout are one bus: it holds until the next access ends
		if (ack[p] != last[p]) begin last[p] = ack[p]; end
		if (ready === 1'b1 && ready10 === 1'b1 && !busy[p] && sent < N && ($urandom(seed) % 3) != 0) begin
			addr[p] = 0;
			addr[p][24:23] = $urandom(seed);
			addr[p][8:1]   = $urandom(seed);
			addr[p][22:14] = {p[1:0], 4'd0, 3'($urandom(seed))};
			din[p] = $urandom(seed);
			{wrh[p], wrl[p]} = (($urandom(seed) % 3) == 0) ? (($urandom(seed) % 3) + 1) : 2'b00;
			isrd[p] = !(wrl[p] | wrh[p]);
			want[p] = shadow[idx(addr[p])];
			if (wrl[p]) shadow[idx(addr[p])][7:0]  = din[p][7:0];
			if (wrh[p]) shadow[idx(addr[p])][15:8] = din[p][15:8];
			req[p] = ~req[p]; busy[p] = 1; sent = sent + 1;
		end
	end
end

// the shared read bus, compared on every clock while the last access to end was a read
reg was_read = 0; reg [3:0] ack_q = 0; integer q;
always @(negedge clk) begin
	for (q = 0; q < 4; q = q + 1) if (ack[q] !== ack_q[q]) begin was_read = isrd[q]; ack_q[q] = ack[q]; end
	if (was_read) begin cmp = cmp + 1; if (dout[0] !== dout10[0]) fail("held word differs", 0); end
end

initial begin
	wait (done >= N);
	repeat (2000) @(posedge clk);
	if (chip.reads < N / 3 || chip.writes < N / 8 || cmp < N) fail("too little ran", 0);
	if (fails == 0 && chip.errors == 0)
		$display("PASS raiden_sdram_tb: %0d requests, %0d reads, %0d writes, %0d refreshes, %0d clocks of held word", done, chip.reads, chip.writes, chip.refreshes, cmp);
	else $display("FAIL raiden_sdram_tb: %0d bench, %0d chip", fails, chip.errors);
	$finish;
end
initial begin #(64'd4000000000 + 64'd200000 * N); $display("FAIL raiden_sdram_tb: timeout, %0d of %0d", done, N); $finish; end
endmodule
