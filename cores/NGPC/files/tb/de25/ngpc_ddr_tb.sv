// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ngpc_ddr.sh: rtl/Mem/ddram.v between two clients and a DDR port with random BUSY and latency. A command is taken
// at a clock with RD or WE high and BUSY low; read data comes later in any clock, or with QUIET = 1 only while BUSY is low.
`timescale 1ns/1ps
module ngpc_ddr_tb;
parameter integer N = 20000, SEED = 1, LAT = 40, BUSY = 1, QUIET = 0;
reg clk = 0; always #5 clk = ~clk;
integer s = SEED, wrong = 0, over_busy = 0, reads = 0, writes = 0, left = 0, quiet = 0, k;
reg         busy = 0, dv = 0, pend = 0;
reg  [63:0] dout = 0, mem [0:1023];
wire [28:0] ra; wire [63:0] din; wire [7:0] be, bc; wire rd, we;
reg         q [1:2], rnw [1:2]; reg [27:1] ad [1:2]; reg [63:0] wd [1:2]; reg [7:0] wbe [1:2];
wire [63:0] o [1:2]; wire rdy [1:2];
ddram dut(.DDRAM_CLK(clk), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(ra), .DDRAM_DOUT(dv ? dout : 64'hx), .DDRAM_DOUT_READY(dv),
	.DDRAM_RD(rd), .DDRAM_DIN(din), .DDRAM_BE(be), .DDRAM_WE(we),
	.ch1_addr(ad[1]), .ch1_dout(o[1]), .ch1_din(wd[1]), .ch1_req(q[1]), .ch1_rnw(rnw[1]), .ch1_be(wbe[1]), .ch1_ready(rdy[1]),
	.ch2_addr(ad[2]), .ch2_dout(o[2]), .ch2_din(wd[2]), .ch2_req(q[2]), .ch2_rnw(rnw[2]), .ch2_be(wbe[2]), .ch2_ready(rdy[2]));
reg nb;
always @(posedge clk) begin
	nb = ($random(s) & BUSY) != 0;
	busy <= nb; dv <= 0;
	if (rd && we) begin wrong = wrong + 1; $display("FAIL RD and WE together"); end
	if ((rd || we) && !busy) begin
		if (ra[28:10] != 19'h18000 || bc != 1) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL address %h, burst %0d", ra, bc); end
		if (we) begin writes = writes + 1; for (k = 0; k < 8; k = k + 1) if (be[k]) mem[ra[9:0]][k*8 +: 8] = din[k*8 +: 8]; end
		else begin
			if (pend) begin wrong = wrong + 1; $display("FAIL a second read before the first's data"); end
			reads = reads + 1; pend = 1; dout <= mem[ra[9:0]]; left = 1 + ($random(s) & 32'h7fffffff) % LAT;
		end
	end else if (pend) begin
		if (left > 0) left = left - 1;
		else if (!QUIET || !nb) begin dv <= 1; pend = 0; if (nb) over_busy = over_busy + 1; end
	end
	quiet = (rdy[1] || rdy[2]) ? 0 : quiet + 1;
	if (quiet > 5000) begin $display("FAIL no answer for 5000 clocks at %0t, %0d reads", $time, reads); $finish; end
end
// each channel has its own 512 words, so its shadow needs no order between the two
reg [63:0] sh [0:1023];
integer done_ = 0;
genvar c;
generate for (c = 1; c <= 2; c = c + 1) begin : ch
	integer t = SEED * 7 + c, i, b;
	reg [9:0] w;
	initial begin
		q[c] = 0; rnw[c] = 1; ad[c] = 0; wd[c] = 0; wbe[c] = 0;
		repeat (4) @(posedge clk);
		for (i = 0; i < N + 512; i = i + 1) begin
			w = {c == 2, i < 512 ? i[8:0] : $random(t)};
			q[c] <= 1; rnw[c] <= i < 512 ? 1'b0 : $random(t); ad[c] <= {15'd0, w, 2'b00} | ($random(t) & 3);
			wd[c] <= {$random(t), $random(t)}; wbe[c] <= i < 512 ? 8'hff : $random(t);
			@(posedge clk) q[c] <= 0;
			#1; while (!rdy[c]) begin @(posedge clk); #1; end
			if (rnw[c]) begin
				if (o[c] !== sh[w]) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL channel %0d word %h is %h, not %h", c, w, o[c], sh[w]); end
			end else for (b = 0; b < 8; b = b + 1) if (wbe[c][b]) sh[w][b*8 +: 8] = wd[c][b*8 +: 8];
			repeat ($random(t) & 3) @(posedge clk);
			@(posedge clk);
		end
		done_ = done_ + 1;
	end
end endgenerate
initial begin
	wait (done_ == 2);
	repeat (50) @(posedge clk);
	if (wrong == 0 && reads + writes == 2 * (N + 512) && (QUIET ? over_busy == 0 : over_busy > N / 10))
		$display("PASS ngpc_ddr seed %0d latency to %0d: %0d reads, %0d writes, %0d words with BUSY high", SEED, LAT, reads, writes, over_busy);
	else $display("FAIL ngpc_ddr seed %0d: %0d wrong, %0d reads, %0d writes, %0d words with BUSY high", SEED, wrong, reads, writes, over_busy);
	$finish;
end
endmodule
