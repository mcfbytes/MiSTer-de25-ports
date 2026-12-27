// SPDX-License-Identifier: GPL-3.0-or-later
// CD data sectors and CDDA through rtl/cd at the OCRAM player's strobe spacing (sys/ocram_ring_rd.sv,
// MISTER_OCRAM_FIO_GAP) with neogeo.sv's strobe: the sector cache, its header and the audio out must be the words sent.
`timescale 1ns/1ns
module tb;
reg clk = 0; always #10 clk = ~clk;
integer errors = 0, GAP = 5, STRETCH = 0;
reg nRESET = 0, dl = 0, wr = 0, cdda_dl = 0, rd = 0;
reg [15:0] d = 0; reg [26:0] a = 0;
// neogeo.sv's ioctl_wr_x: one clock here, or the DE10's 16 (+stretch=1, which must lose words)
reg wr_x = 0; reg [3:0] cnt = 0;
always @(posedge clk) if (STRETCH == 0) wr_x <= wr;
	else if (wr) begin cnt <= 15; wr_x <= 1; end else if (cnt != 0) cnt <= cnt - 1'd1; else wr_x <= 0;
wire data_ready, cdda_ready; wire [15:0] L, R;
cd_sys #(.MCLK(4833565)) cd(.nRESET(nRESET), .CLK_68KCLK_EN(1'b0), .M68K_ADDR(23'd0), .M68K_DATA(16'd0), .M68K_DOUT(), .A22Z(1'b1), .A23Z(1'b1),
	.nLDS(1'b1), .nUDS(1'b1), .M68K_RW(1'b1), .nAS(1'b1), .nDTACK(1'b1), .SYSTEM_CDx(1'b1), .CD_REGION(2'd0), .CD_SPEED(2'd0),
	.IACK(1'b0), .clk_sys(clk), .CDD_STATUS_IN(40'd0), .CDD_STATUS_LATCH(1'b0), .CD_DATA_DOWNLOAD(dl), .CD_DATA_WR(wr_x & dl), .CD_DATA_DIN(d),
	.CD_DATA_ADDR(a[11:1]), .CD_DATA_WR_READY(data_ready), .CDDA_RD(rd), .CDDA_WR(wr_x & cdda_dl), .CD_AUDIO_L(L), .CD_AUDIO_R(R),
	.CDDA_WR_READY(cdda_ready), .CD_LID(1'b0), .nBG(1'b1), .DMA_DATA_IN(16'd0), .DMA_SDRAM_BUSY(1'b0));
reg [15:0] sec [0:1175];
task send(input integer kind);
	integer i;
	for (i = 0; i < 1176; i = i + 1) sec[i] = $urandom;
	if (kind == 0) dl <= 1; else cdda_dl <= 1;
	repeat (4) @(posedge clk);
	for (i = 0; i < 1176; i = i + 1) begin a <= 2 * i; d <= sec[i]; wr <= 1; @(posedge clk); wr <= 0; repeat (GAP - 1) @(posedge clk); end
	dl <= 0; cdda_dl <= 0; repeat (20) @(posedge clk);
endtask
task bad(input string w, input integer i, input [31:0] g, input [31:0] e);
	errors = errors + 1; if (errors < 6) $display("FAIL %s %0d: %h, sent %h", w, i, g, e);
endtask
integer g, s, i, b, k;
initial begin
	void'($value$plusargs("stretch=%d", STRETCH));
	repeat (10) @(posedge clk); nRESET <= 1; repeat (10) @(posedge clk);
	force cd.CD_nRESET_DRIVE = 1;
	for (g = 4; g <= 24; g = (g == 7) ? 24 : g + 1) begin
		GAP = g;
		for (s = 0; s < 4; s = s + 1) begin
			while (!data_ready) @(posedge clk);
			b = ~cd.CACHE_RD_BANK & 1;
			send(0);
			if (cd.CACHE_WR_BANK != b) bad("sector bank", s, cd.CACHE_WR_BANK, b);
			if ({cd.HEAD_1[b], cd.HEAD_0[b], cd.HEAD_3[b], cd.HEAD_2[b]} !== {sec[6], sec[7]}) bad("header", g, {cd.HEAD_1[b], cd.HEAD_0[b], cd.HEAD_3[b], cd.HEAD_2[b]}, {sec[6], sec[7]});
			for (i = 0; i < 1024; i = i + 1) if ({cd.CACHE.mem[b * 2048 + 2 * i + 1], cd.CACHE.mem[b * 2048 + 2 * i]} !== sec[8 + i])
				bad("sector word", i, {cd.CACHE.mem[b * 2048 + 2 * i + 1], cd.CACHE.mem[b * 2048 + 2 * i]}, sec[8 + i]);
			if (data_ready && s == 0) bad("ready with a sector waiting", g, 1, 0);
		end
		// CDDA: a sector in, 588 stereo samples out
		for (s = 0; s < 3; s = s + 1) begin
			while (!cdda_ready) @(posedge clk);
			send(1);
			for (i = 0; i < 588; i = i + 1) begin
				rd <= 1; repeat (3) @(posedge clk); rd <= 0; repeat (3) @(posedge clk);
				if ({R, L} !== {sec[2 * i + 1], sec[2 * i]}) bad("CDDA sample", i, {R, L}, {sec[2 * i + 1], sec[2 * i]});
			end
		end
		$display("strobe every %0d clocks: 4 data sectors, 3 audio sectors, errors so far %0d", g, errors);
	end
	$display("%s neogeo_cdsec: %0d errors", errors != 0 ? "FAIL" : "PASS", errors);
	$finish;
end
initial begin #400000000; $display("FAIL neogeo_cdsec: timeout"); $finish; end
endmodule
