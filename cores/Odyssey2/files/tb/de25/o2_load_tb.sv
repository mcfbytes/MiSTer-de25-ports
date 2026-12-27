// SPDX-License-Identifier: GPL-3.0-or-later
// A second file that starts 0 to 3 ms after a 12 KB cartridge (tb/de25/o2_load.sh). The host model stops at ioctl_wait as
// hps_io's link does: the frame that opens a download is held until the wait falls (sys/lw_lane.sv, lw_link_seq).
`timescale 1ns/1ps
module tb;
	import cart_pkg::*;
	logic clk = 0; always #14 clk = ~clk;       // 35.7 MHz
	logic dl = 0, wr = 0;
	logic [7:0] idx = 8'd1, dout = 0;
	logic [24:0] addr = 0;
	logic [13:0] wa; logic [7:0] wd, rd; logic we;
	logic [8:0] ca; logic [7:0] cd; logic ce;
	logic busy, stop, cold;
	logic [14:0] size; logic [31:0] crc;
	/* verilator lint_off PINCONNECTEMPTY */
	o2_load dut(.clk(clk), .ioctl_download(dl), .ioctl_index(idx), .ioctl_wr(wr), .ioctl_addr(addr), .ioctl_dout(dout),
		.osd_type_i(CART_NONE), .osd_pin_b_i(2'd0), .rom_wr_addr(wa), .rom_wr_data(wd), .rom_wr_en(we), .rom_rd_data(rd),
		.chr_wr_addr(ca), .chr_wr_data(cd), .chr_wr_en(ce), .type_o(), .rom_aw_o(), .b_gnd_o(), .size_o(size), .crc_o(crc),
		.model_o(), .voice_o(), .busy_o(busy), .wait_o(stop), .cold_start_o(cold));
	/* verilator lint_on PINCONNECTEMPTY */
	logic [7:0] rom [16384];
	logic [7:0] chr [512];
	always_ff @(posedge clk) begin
		rd <= rom[wa];
		if (we) rom[wa] <= wd;
		if (ce) chr[ca] <= cd;
	end
	int colds = 0, held = 0, fails = 0;
	always @(posedge clk) begin
		if (cold) colds++;
		if (stop && dl) begin fails++; $display("FAIL ioctl_wait during a download"); end
	end
	function automatic logic [7:0] pat(input int seed, input int i);
		return 8'((i * 7 + (i >> 8) * 13 + seed * 91) ^ (i >> 3));
	endfunction
	function automatic logic [31:0] crc_of(input int seed, input int n);
		logic [31:0] c = 32'hFFFF_FFFF;
		for (int i = 0; i < n; i++) begin
			c ^= {24'd0, pat(seed, i)};
			for (int b = 0; b < 8; b++) c = c[0] ? (c >> 1) ^ 32'hEDB8_8320 : c >> 1;
		end
		return ~c;
	endfunction
	// one file: held while the wait is up, then a byte each 6 clocks
	task automatic send(input logic [7:0] i, input int seed, input int n);
		repeat (3) @(negedge clk);
		while (stop) begin held++; @(negedge clk); end
		idx = i; dl = 1; repeat (4) @(negedge clk);
		for (int k = 0; k < n; k++) begin
			addr = 25'(k); dout = pat(seed, k); wr = 1; @(negedge clk); wr = 0; repeat (5) @(negedge clk);
		end
		dl = 0;
	endtask
	task automatic idle(); repeat (4) @(negedge clk); while (busy) @(negedge clk); repeat (4) @(negedge clk); endtask
	int gaps [8] = '{0, 1, 500, 5000, 20000, 40000, 41200, 100000};
	initial begin
		foreach (gaps[g]) begin
			// a cartridge after a cartridge
			colds = 0; send(8'd1, 1, 12288); repeat (gaps[g]) @(negedge clk); send(8'd1, 2 + g, 4096); idle();
			if (size != 4096 || crc != crc_of(2 + g, 4096) || colds != 2) begin
				fails++; $display("FAIL gap %0d: size %0d crc %h colds %0d", gaps[g], size, crc, colds);
			end
			for (int k = 0; k < 4096; k++) if (rom[k] != pat(2 + g, k)) begin
				fails++; $display("FAIL gap %0d: byte %0d", gaps[g], k); break;
			end
			// a font after a cartridge
			send(8'd1, 1, 12288); repeat (gaps[g]) @(negedge clk); send(8'd3, 20 + g, 512); idle();
			for (int k = 0; k < 512; k++) if (chr[k] != pat(20 + g, k)) begin
				fails++; $display("FAIL gap %0d: font byte %0d", gaps[g], k); break;
			end
			if (size != 12288 || crc != crc_of(1, 12288)) begin fails++; $display("FAIL gap %0d: the first cartridge", gaps[g]); end
		end
		if (held == 0) begin fails++; $display("FAIL the wait never held a file"); end
		if (fails == 0) $display("OK o2_load: %0d gaps, held %0d clocks in all", $size(gaps), held);
		$finish;
	end
endmodule
