// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tgfx_fifo.sh: the CD FIFOs of de25/rtl/tgfx_fifo_a5.vhd against Intel's scfifo and dcfifo_mixed_widths models
// with the DE10 wrappers' parameters: empty and full on every clock, q on every clock the FIFO is not empty.
`timescale 1ns/1ps

module fifo_case #(parameter string NAME = "", parameter KIND = 0, WIDTH = 8) (input clk, input [31:0] N, output reg done = 0);
	reg aclr = 1, sclr = 0, wr = 0, rd = 0;
	reg [WIDTH-1:0] d = 0;
	wire [WIDTH-1:0] qa, qb;
	wire ea, eb, fa, fb;
	generate
	if (KIND == 0) begin
		scfifo #(.add_ram_output_register("OFF"), .intended_device_family("Cyclone V"), .lpm_numwords(4096), .lpm_showahead("ON"),
			.lpm_type("scfifo"), .lpm_width(32), .lpm_widthu(12), .overflow_checking("ON"), .underflow_checking("ON"), .use_eab("ON"))
			a(.clock(clk), .data(d), .rdreq(rd), .sclr(sclr | aclr), .wrreq(wr), .empty(ea), .full(fa), .q(qa), .aclr(1'b0));
		CDDA_FIFO b(.clock(clk), .data(d), .rdreq(rd), .sclr(sclr | aclr), .wrreq(wr), .empty(eb), .full(fb), .q(qb));
	end
	else if (KIND == 1) begin
		scfifo #(.add_ram_output_register("OFF"), .intended_device_family("Cyclone V"), .lpm_numwords(490), .lpm_showahead("ON"),
			.lpm_type("scfifo"), .lpm_width(8), .lpm_widthu(9), .overflow_checking("ON"), .underflow_checking("ON"), .use_eab("ON"))
			a(.clock(clk), .data(d), .rdreq(rd), .sclr(sclr | aclr), .wrreq(wr), .empty(ea), .full(fa), .q(qa), .aclr(1'b0));
		CDSUBC_FIFO b(.clock(clk), .data(d), .rdreq(rd), .sclr(sclr | aclr), .wrreq(wr), .empty(eb), .full(fb), .q(qb));
	end
	else begin
		dcfifo_mixed_widths #(.intended_device_family("Cyclone V"), .lpm_numwords(4096), .lpm_showahead("ON"),
			.lpm_type("dcfifo_mixed_widths"), .lpm_width(8), .lpm_widthu(12), .lpm_widthu_r(12), .lpm_width_r(8),
			.overflow_checking("ON"), .rdsync_delaypipe(4), .read_aclr_synch("OFF"), .underflow_checking("ON"), .use_eab("ON"),
			.write_aclr_synch("OFF"), .wrsync_delaypipe(4))
			a(.aclr(aclr), .data(d), .rdclk(clk), .rdreq(rd), .wrclk(clk), .wrreq(wr), .wrfull(fa), .q(qa), .rdempty(ea));
		SCSI_FIFO b(.aclr(aclr), .data(d), .rdclk(clk), .rdreq(rd), .wrclk(clk), .wrreq(wr), .wrfull(fb), .q(qb), .rdempty(eb));
	end
	endgenerate

	integer n = 0, bad = 0, words = 0, fulls = 0, empties = 0, clears = 0, phase = 0;
	always @(posedge clk) if (!done) begin
		n = n + 1;
		// each phase of about 3000 clocks leans to filling, to draining, or neither; the last is one word at a time
		if ($urandom % (KIND == 1 ? 600 : KIND == 0 ? 9000 : 4000) == 0) phase = (phase + 1 + $urandom % 2) % 4;
		aclr <= n < 8;
		sclr <= KIND != 2 && n > 20 && ($urandom % (KIND == 1 ? 3000 : 20000) == 0);
		wr   <= n > 20 && (phase == 0 ? $urandom % 16 != 0 : phase == 1 ? $urandom % 8 == 0 : phase == 2 ? $urandom % 2 : $urandom % 16 == 0);
		rd   <= n > 20 && (phase == 0 ? $urandom % 8 == 0 : phase == 1 ? $urandom % 8 != 0 : phase == 2 ? $urandom % 2 : $urandom % 3 == 0);
		d    <= $urandom;
	end
	always @(negedge clk) if (n > 20 && !done) begin
		if (ea !== eb || fa !== fb || (!ea && qa !== qb)) begin
			bad = bad + 1;
			if (bad < 6) $display("%s clock %0d: empty %b %b full %b %b q %h %h", NAME, n, ea, eb, fa, fb, qa, qb);
		end
		if (rd && !ea) words = words + 1;
		if (fa) fulls = fulls + 1;
		if (ea) empties = empties + 1;
		if (sclr) clears = clears + 1;
		if (n >= N) begin
			done <= 1;
			$display("%s %s: %0d clocks, %0d words read, full on %0d, empty on %0d, clears %0d, mismatches %0d",
				bad == 0 && words > 1000 && fulls > 0 ? "PASS" : "FAIL", NAME, n, words, fulls, empties, clears, bad);
		end
	end
endmodule

module tgfx_fifo_tb;
	reg clk = 0;
	always #5 clk = ~clk;
	reg [31:0] N = 400000;
	initial void'($value$plusargs("n=%d", N));
	wire [2:0] done;
	fifo_case #(.NAME("CDDA_FIFO"),   .KIND(0), .WIDTH(32)) c0(clk, N, done[0]);
	fifo_case #(.NAME("CDSUBC_FIFO"), .KIND(1), .WIDTH(8))  c1(clk, N, done[1]);
	fifo_case #(.NAME("SCSI_FIFO"),   .KIND(2), .WIDTH(8))  c2(clk, N, done[2]);
	always @(posedge clk) if (&done) $finish;
endmodule
