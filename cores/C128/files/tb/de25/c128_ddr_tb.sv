// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/iec_drive/iec_ddram.sv's two bridges and arbiter with the DE25-Nano's hold: writes and reads of two drives and a
// video reader on a CLK_VIDEO that changes speed under way. idle only when nothing is owed, and no word lost over a hold.
`timescale 1ps/1ps
module c128_ddr_tb;
parameter integer SEED = 1, HOLDS = 60, DV = 0;
reg clk = 0;  always #15859 clk = ~clk;
reg ca = 0;   always #7930 ca = ~ca;
reg cb = 0;   initial begin #1234; forever #7812 cb = ~cb; end
reg vsel = 0; wire cv;
mm_clkmux #(.DSEL(DV)) mux(.inclk0x(ca), .inclk1x(cb), .clkselect(vsel), .outclk(cv));
integer bad = 0, s = SEED, sv = SEED + 1, sm = SEED + 2;
task automatic fail(input string m); begin bad = bad + 1; if (bad < 8) $display("BENCH %s at %0t", m, $time); end endtask

wire [1:0] d_rd, d_we, d_busy, d_rdy; wire [1:0][28:0] d_ad; wire [1:0][7:0] d_bl; wire [1:0][63:0] d_wd;
reg quiesce = 0; reg [1:0] qs = 0; wire idle; always @(posedge cv) qs <= {qs[0], quiesce};
reg v_rd = 0; reg [28:0] v_ad = 0; wire v_busy, v_rdy;
wire b_rd, b_we; wire [28:0] b_ad; wire [7:0] b_bl, b_be; wire [63:0] b_wd; reg b_busy = 0, b_rdy = 0; reg [63:0] b_q = 0;
iec_ddram_arbiter arb(.clk(cv), .video_rd(v_rd), .video_we(1'b0), .video_addr(v_ad), .video_burst(8'd64), .video_be(8'hff),
	.video_data(64'd0), .video_busy(v_busy), .video_ready(v_rdy), .drive_rd(d_rd), .drive_we(d_we), .drive_addr(d_ad),
	.drive_burst(d_bl), .drive_data(d_wd), .drive_busy(d_busy), .drive_ready(d_rdy), .quiesce(qs[1]), .idle(idle),
	.ddr_busy(b_busy), .ddr_ready(b_rdy), .ddr_rd(b_rd), .ddr_we(b_we), .ddr_addr(b_ad), .ddr_burst(b_bl), .ddr_be(b_be), .ddr_data(b_wd));

// the memory: a word's contents is its address until it is written; a read answers after 5 to 60 clocks, with gaps
reg [63:0] mem [0:4095]; integer i; initial for (i = 0; i < 4096; i = i + 1) mem[i] = {32'hC128, i};
integer owed = 0, lag = 0; reg [28:0] ra = 0;
always @(posedge cv) begin
	b_rdy <= 0; b_busy <= $unsigned($random(sm)) % 4 == 0 || owed > 1;
	if (b_we && !b_busy) mem[b_ad[11:0]] <= b_wd;
	if (b_rd && !b_busy) begin if (owed != 0) fail("a read on top of a read"); owed = b_bl; ra = b_ad; lag = 5 + $unsigned($random(sm)) % 56; end
	else if (lag > 0) lag = lag - 1;
	else if (owed > 0 && $unsigned($random(sm)) % 4 != 0) begin b_rdy <= 1; b_q <= mem[ra[11:0]]; ra = ra + 1; owed = owed - 1; end
	if (idle && qs[1] && (owed != 0 || b_rd || b_we || b_rdy)) fail("idle with a transfer under way");
end

// the video reader: 64 words
integer vn = 0, vlines = 0;
always @(posedge cv) begin
	if (v_rd && !v_busy) begin v_rd <= 0; vn = 0; end
	else if (!v_rd && vn == 64 - 64 * (vlines == 0) && $unsigned($random(sv)) % 200 == 0) begin v_rd <= 1; v_ad <= {17'd0, 6'd48 + 6'($unsigned($random(sv)) % 16), 6'd0}; vlines = vlines + 1; end
	if (v_rdy) begin if (b_q !== {32'hC128, 20'd0, v_ad[11:0] + 12'(vn)}) fail("a video word"); vn = vn + 1; end
end

// a drive: 32 words written at a place of its own, then read back
genvar d;
generate for (d = 0; d < 2; d = d + 1) begin : drv
	reg req = 0, wr = 0, pw = 0; reg [28:0] ad = 0; reg [4:0] pa = 0; reg [63:0] pd = 0; wire rdy, val; wire [63:0] q;
	iec_ddram_bridge br(.clk_sys(clk), .req(req), .addr(ad), .words(6'd32), .write(wr), .pack_we(pw), .pack_addr(pa), .pack_data(pd),
		.ready(rdy), .valid(val), .data(q), .clk_video(cv), .ddr_rd(d_rd[d]), .ddr_we(d_we[d]), .ddr_addr(d_ad[d]),
		.ddr_burst(d_bl[d]), .ddr_wdata(d_wd[d]), .ddr_busy(d_busy[d]), .ddr_ready(d_rdy[d]), .ddr_data(b_q));
	integer k, n = 0, got = 0, sd = SEED * 7 + d; reg [31:0] tag = 0;
	always @(posedge clk) if (val) begin
		if (q !== {tag, 32'(got)}) fail($sformatf("drive %0d word %0d: %h, wanted %h", d, got, q, {tag, 32'(got)}));
		got = got + 1;
	end
	initial forever begin
		repeat (20 + $unsigned($random(sd)) % 400) @(posedge clk);
		tag = $random(sd); ad <= 29'(d * 1024 + 32 * ($unsigned($random(sd)) % 32));
		for (k = 0; k < 32; k = k + 1) begin pw <= 1; pa <= 5'(k); pd <= {tag, 32'(k)}; @(posedge clk); end
		pw <= 0; wr <= 1; req <= 1; @(posedge clk); req <= 0; repeat (2) @(posedge clk); while (!rdy) @(posedge clk);
		got = 0; wr <= 0; req <= 1; @(posedge clk); req <= 0; repeat (2) @(posedge clk); while (!rdy) @(posedge clk);
		repeat (4) @(posedge clk); if (got != 32) fail($sformatf("drive %0d got %0d words", d, got)); n = n + 1;
	end
end endgenerate

integer h; time t;
initial begin
	#1000000;
	for (h = 0; h < HOLDS; h = h + 1) begin
		#($unsigned($random(s)) % 60000000 + 20000000);
		if (h % 2) vsel = ~vsel;                               // 40/80: no hold, in the middle of anything
		else begin
			quiesce = 1; t = $time; wait (idle);                 // the region switch: nothing moves until it is let go
			if ($time - t > 20000000) fail("the hold took over 20 us");
			repeat (200) begin @(posedge cv); if (b_rd || b_we || !idle) fail("a request during the hold"); end
			quiesce = 0;
		end
	end
	if (bad == 0 && vlines > 20 && drv[0].n > 10 && drv[1].n > 10) $display("PASS: %0d holds and changes, %0d and %0d drive rounds, %0d lines", HOLDS, drv[0].n, drv[1].n, vlines);
	else $display("FAIL: bad %0d, %0d and %0d drive rounds, %0d lines", bad, drv[0].n, drv[1].n, vlines);
	$finish;
end
initial begin #(64'd200000000 * HOLDS + 64'd10000000000) $display("FAIL timeout"); $finish; end
endmodule
