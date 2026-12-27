// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/video_packet_fifo.sv (98.32 to 54 MHz) and image_fifo.sv (one clock) against queues; with GNW_MF also image_fifo
// beside rtl/ip/image_fifo.v on Intel's own model, output for output. gnw_fifo.sh runs it.
`timescale 1ps/1ps
module gnw_fifo_tb;
integer n = 200000, seed = 1;
integer bad = 0;
reg wclk = 0, rclk = 0;
always #5085 wclk = ~wclk;
always #9259 rclk = ~rclk;

task fail(input [8*40-1:0] what);
	begin bad = bad + 1; if (bad < 10) $display("FAIL %0s at %0t", what, $time); end
endtask

// ---- the packet FIFO: every word once, in order, valid whenever rdempty is low; both levels on the safe side
reg         aclr = 1, wr = 0, rq = 0;
reg  [29:0] d = 0;
wire [29:0] q;
wire        full, empty;
wire  [9:0] wl, rl;
video_packet_fifo pf(.aclr(aclr), .wrclk(wclk), .wrreq(wr), .data(d), .wrfull(full), .wrusedw(wl),
	.rdclk(rclk), .rdreq(rq), .q(q), .rdempty(empty), .rdusedw(rl));
reg  [29:0] mem [0:4095];
integer wp = 0, rp = 0, wrate = 8, rrate = 8, maxl = 0, reads = 0, clears = 0, fulls = 0, quiet = 0;
reg     w_ok = 0;          // the writer may write: three wclk after aclr fell, as fifo_write_reset_pipe does
reg [2:0] w_pipe = 7;
always @(posedge wclk or posedge aclr) if (aclr) w_pipe <= 7; else w_pipe <= {w_pipe[1:0], 1'b0};
always @(posedge wclk) if (aclr) wp = 0; else begin
	if (wr) begin
		if (full) fulls = fulls + 1;
		else begin mem[wp % 4096] = d; wp = wp + 1; end
	end
	if (wp - rp > maxl) maxl = wp - rp;
	if (wp - rp > 1024) fail("more than 1024 words");
end
always @(negedge wclk) begin
	wr = !w_pipe[2] && !aclr && ($unsigned($random(seed)) % 16 < wrate);
	d = $random(seed);
end
// wrusedw may be late about reads (too high), never about writes: checked half a clock after each edge
always @(negedge wclk) if (!aclr && !w_pipe[2] && !full && wl < wp - rp && wp - rp < 1024) fail("wrusedw too low");
always @(posedge rclk) if (aclr) rp = 0; else if (rq && !empty) begin
	if (rp >= wp) fail("read of a word not written");
	else if (q !== mem[rp % 4096]) fail("wrong word");
	rp = rp + 1; reads = reads + 1;
end
always @(negedge rclk) begin
	if (!aclr && !empty && q !== mem[rp % 4096]) fail("q is not the head while rdempty is low");
	if (!aclr && rl > wp - rp) fail("rdusedw too high");
	quiet = (empty && wp > rp) ? quiet + 1 : 0;
	if (quiet > 8) fail("rdempty stuck");
	rq = $unsigned($random(seed)) % 16 < rrate;
end
integer k;
initial begin
	if ($value$plusargs("n=%d", n)) ;
	repeat (10) @(posedge rclk);
	for (k = 0; k < 60; k = k + 1) begin
		@(posedge rclk) #100 aclr = 0;
		wrate = 1 + $unsigned($random(seed)) % 16;
		rrate = (k % 6 == 0) ? 0 : 1 + $unsigned($random(seed)) % 16;   // 0: to full
		repeat (n / 60) @(posedge rclk);
		#100 aclr = 1; clears = clears + 1;
		repeat (8) @(posedge rclk);
	end
	$display("packet FIFO: %0d words read, highest level %0d, %0d writes refused at full, %0d clears", reads, maxl, fulls, clears);
	if (maxl < 1024 || fulls == 0 || reads < n / 4) fail("the packet FIFO was not exercised");
	verdict;
end

// ---- the line FIFO: q is 0 after a clear, then the word last read
reg         c2 = 1, w2 = 0, r2 = 0;
reg  [23:0] d2 = 0;
wire [23:0] q2;
wire        e2, f2;
image_fifo lf(.aclr(c2), .data(d2), .rdclk(wclk), .rdreq(r2), .wrclk(wclk), .wrreq(w2), .q(q2), .rdempty(e2), .rdusedw(),
	.wrfull(f2), .wrusedw());
reg  [23:0] m2 [0:1023];
reg  [23:0] hold = 0;
integer     w2p = 0, r2p = 0, lines = 0;
always @(posedge wclk) begin
	if (c2) begin w2p = 0; r2p = 0; hold = 0; lines = lines + 1; end
	else begin
		if (r2 && r2p < w2p) begin hold = m2[r2p % 1024]; r2p = r2p + 1; end
		if (w2 && w2p - r2p < 1024) begin m2[w2p % 1024] = d2; w2p = w2p + 1; end
	end
end
always @(negedge wclk) begin
	if (q2 !== hold) fail("image_fifo: q");
	if (e2 !== (w2p == r2p)) fail("image_fifo: rdempty");
	c2 = $unsigned($random(seed)) % 2000 == 0;
	w2 = $unsigned($random(seed)) % 3 == 0;
	r2 = $unsigned($random(seed)) % 3 == 0 && w2p - r2p > 8;
	d2 = $random(seed);
end
`ifdef GNW_MF
// Intel's model of the DE10's FIFO; both are read with 8 words or more waiting, so its later rdempty does not count
wire [23:0] q3;
image_fifo_de10 mf(.aclr(c2), .data(d2), .rdclk(wclk), .rdreq(r2), .wrclk(wclk), .wrreq(w2), .q(q3), .rdempty(), .rdusedw(),
	.wrfull(), .wrusedw());
integer same = 0, since = 0;
always @(negedge wclk) begin
	since = c2 ? 0 : since + 1;
	if (since > 8) begin same = same + 1; if (q3 !== q2) fail("image_fifo differs from the DE10's"); end
end
`endif

task verdict;
	begin
		$display("line FIFO: %0d clears", lines);
`ifdef GNW_MF
		$display("line FIFO beside Intel's model: %0d clocks", same);
		if (same < 1000) bad = bad + 1;
`endif
		if (bad == 0) $display("PASS"); else $display("FAIL: %0d", bad);
		$finish;
	end
endtask
endmodule
