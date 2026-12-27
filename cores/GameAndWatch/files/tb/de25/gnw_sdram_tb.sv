// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_burst.sv and image_fifo.sv under the core's own rgb_controller.sv, on the strict chip model: a package's
// words written, then a native 720x720 picture (or the 360x240 one) read and compared pixel by pixel. gnw_sdram.sh runs it.
`timescale 1ps/1ps
module gnw_sdram_tb;
parameter integer PH    = 5085;   // SDRAM_CLK's phase, ps
parameter integer XRET  = 4000;   // chip pins to FPGA pins
parameter integer LINES = 720;
parameter integer CRT   = 0;
parameter integer WRITES = 3000;
parameter integer SPARE = 39;     // clocks from a pixel's write into the FIFO to its read: gnw_linebudget.py's 38, plus 1
parameter integer CL    = 2;
localparam integer T = 10171;

reg clk = 0, clk_ph = 0, reset = 1;
always #(T/2) clk = ~clk;
always @(clk) clk_ph <= #PH clk;

wire [15:0] dq;
wire [12:0] a;
wire  [1:0] ba, dqm;
wire        ncs, nwe, nras, ncas, cke, sclk;
wire        avail, dav, rd, eb;
wire [15:0] q;
wire [24:0] raddr;
reg         wr = 0;
reg  [24:0] waddr = 0;
reg  [15:0] wdata = 0;

sdram_burst #(.CAS_LATENCY(CL)) dut(.clk(clk), .clk_ph(clk_ph), .reset(reset), .init_complete(),
	.p0_addr(wr ? waddr : raddr), .p0_data(wdata), .p0_byte_en(2'b11), .p0_q(q), .p0_wr_req(wr), .p0_rd_req(rd),
	.p0_end_burst_req(eb), .p0_available(avail), .p0_ready(), .p0_data_available(dav),
	.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQM(dqm), .SDRAM_BA(ba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras),
	.SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .SDRAM_CLK(sclk));
gnw_sdram_model #(.TCK(T), .XRET(XRET), .NO_TRAS_LOCKOUT(1)) chip(.clk(sclk), .a(a), .ba(ba), .ncs(ncs), .nras(nras),
	.ncas(ncas), .nwe(nwe), .dqml(dqm[0]), .dqmh(dqm[1]), .dq(dq));

// the raster: a pixel every 3 clocks (native) or 14 (CRT, a little faster than its 14.6), from an hblank on
localparam integer FULL = CRT ? 240 : 720, ACT = CRT ? 360 : 720, TOT = CRT ? 429 : 756, STEP = CRT ? 14 : 3;
reg         busy_dl = 1, hb = 0, de = 0, ce = 0;
reg   [9:0] y = 0;
integer     x = 0, ph = 0, line = -1;
wire [23:0] bg, mk;
rgb_controller rgb(.clk_sys_99_287(clk), .clk_vid_33_095(clk), .reset(busy_dl), .ce_pix(ce), .crt_video(CRT != 0),
	.use_crt_assets(CRT != 0), .hblank_int(hb), .video_y(y), .de_int(de), .background_rgb(bg), .mask_rgb(mk),
	.sd_data_available(dav), .sd_out(q), .sd_rd(rd), .sd_end_burst(eb), .sd_rd_addr(raddr));

function [15:0] word(input integer yy, input integer n);
	integer ad;
	begin
		ad = yy * ACT * 3 + n + (CRT ? 25'h180000 : 0);
		word = chip.peek(ad >> 23, ad >> 10, ad);
	end
endfunction

integer bad = 0, seen = 0, under = 0, spare = 1000000, npop, nwr, i, j, stop = 0;
integer t_wr [0:1023];
integer cyc = 0;
reg [47:0] want;
always @(posedge clk) begin
	cyc <= cyc + 1;
	if (rgb.fifo_clear) begin nwr = 0; npop = 0; end
	else begin
		if (rgb.fifo_write) begin t_wr[nwr % 1024] = cyc; nwr = nwr + 1; end
		if (de && ce) begin
			if (rgb.background_image_fifo.rdempty) under = under + (line > 0);
			else if (line > 0 && cyc - t_wr[npop % 1024] < spare) spare = cyc - t_wr[npop % 1024];
			npop = npop + 1;
		end
	end
	// the outputs beside pixel x of this line: the word x-1 of the picture, 0 for the first (as on the DE10)
	if (!busy_dl && de && ce && line > 0) begin
		want = 0;
		if (x > 0) for (j = 0; j < 3; j = j + 1) 
			{want[24 + 8*j +: 8], want[8*j +: 8]} = word(y, 3*(x-1) + j);
		seen = seen + 1;
		if ({bg[7:0], bg[15:8], bg[23:16]} !== want[23:0] || {mk[7:0], mk[15:8], mk[23:16]} !== want[47:24]) begin
			bad = bad + 1;
			if (bad < 5) $display("FAIL line %0d pixel %0d: %h %h, want %h", y, x, bg, mk, want);
		end
	end
	if (!busy_dl) begin
		ce <= ph == STEP - 2;
		ph <= ph == STEP - 1 ? 0 : ph + 1;
		if (ce) begin
			if (x == TOT - 1) begin x <= 0; line <= line + 1; y <= y == FULL - 1 ? 0 : y + 1; end
			else x <= x + 1;
			hb <= !(x == TOT - 1 || x < ACT - 1);
			de <= x == TOT - 1 || x < ACT - 1;
		end
	end
end

integer e, w0;
reg [15:0] ref_ [0:4095];
initial begin
	repeat (20) @(posedge clk);
	reset <= 0;
	wait (dut.init_complete);
	// the download: word after word, each as soon as p0_available allows, some with a pause
	w0 = 25'h0 + 1024 - 40;
	for (i = 0; i < WRITES; i = i + 1) begin
		@(posedge clk); while (!avail) @(posedge clk);
		if ($random % 5 == 0) begin repeat ($unsigned($random) % 9) @(posedge clk); while (!avail) @(posedge clk); end
		wr <= 1; waddr <= w0 + i; wdata <= $random; @(posedge clk); wr <= 0; ref_[i % 4096] = wdata; @(posedge clk);
	end
	repeat (40) @(posedge clk);
	for (i = WRITES > 4096 ? WRITES - 4096 : 0; i < WRITES; i = i + 1)
		if (chip.peek(0, (w0 + i) >> 10, w0 + i) !== ref_[i % 4096]) begin bad = bad + 1; if (bad < 5) $display("FAIL write %0d", i); end
	x = ACT; y = FULL - 1; hb = 1; de = 0;
	@(posedge clk); busy_dl <= 0;
	wait (line == LINES + 1);
	chip.report("chip");
	e = chip.errors(0);
	$display("gnw_sdram: %0d pixels, %0d wrong, %0d reads of an empty FIFO, least spare %0d clocks, %0d chip violations, %0d burst words",
		seen, bad, under, spare, e, chip.n_burst);
	if (bad == 0 && under == 0 && e == 0 && seen == LINES * ACT && spare >= SPARE && chip.max_ref < 9000000) $display("PASS");
	else $display("FAIL verdict");
	$finish;
end
initial begin #(64'd60_000_000_000); $display("FAIL timeout"); $finish; end
endmodule
