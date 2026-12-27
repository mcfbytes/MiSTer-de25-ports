// SPDX-License-Identifier: GPL-3.0-or-later
// The TED's change of TV standard on a running machine (de25/rtl/pll.sv) with the tape image's DDR client
// (de25/rtl/ddram_a5.sv); C16.sv's tape and wait logic is copied here. A download and a playing tape must lose no byte
// while the standard changes, no clock may make a short pulse, and no read may be owed when the clocks move.
`timescale 1ps/1ps
module pll_model #(parameter integer T = 35240, parameter integer START = 0) (input rst, output reg o0, output reg o1, output reg locked);
	initial begin {o0, o1, locked} = 0; wait(!rst); #(START);   // START after the wait, or it moves nothing
		fork
			forever begin o0 = 1; #(T/2) o0 = 0; #(T-T/2); end
			forever begin o1 = 1; #(T/4) o1 = 0; #(T/4); end
			begin #300000 locked = 1; end
		join
	end
endmodule
// periods that divide by four; 35242 and 34921 ps in the build
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output locked);
	pll_model #(.T(35240)) m(rst, outclk_0, outclk_1, locked);
	assign outclk_2 = outclk_0;
endmodule
module de25_pll_vid(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output locked);
	parameter integer START = 1234;
	pll_model #(.T(34920), .START(START)) m(rst, outclk_0, outclk_1, locked);
	assign outclk_2 = outclk_0;
endmodule
// intelclkctrl's glitch-free selector as it is generated: three flops an input, the last on the falling edge
module core_clkmux(input inclk0x, input inclk1x, input clkselect, output outclk);
	reg [1:0] e0 = 0, e1 = 0, e2 = 0;
	wire q0 = ~clkselect & ~e2[1], q1 = clkselect & ~e2[0];
	always @(posedge inclk0x) begin e0[0] <= q0; e1[0] <= e0[0]; end
	always @(negedge inclk0x) e2[0] <= e1[0];
	always @(posedge inclk1x) begin e0[1] <= q1; e1[1] <= e0[1]; end
	always @(negedge inclk1x) e2[1] <= e1[1];
	assign outclk = (inclk0x & e2[0]) | (inclk1x & e2[1]);
endmodule

module tb;
	parameter integer NTSC_START = 1234, CHANGES = 40, BYTES = 4000, SEED = 5;
	defparam pll.pll_vid.START = NTSC_START;
	reg clk50 = 0; always #10000 clk50 = ~clk50;
	reg rst_ntsc = 1; initial #500000 rst_ntsc = 0;
	wire clk, vid, quiesce;

	// ---- C16.sv
	reg pal = 1, c16_pal = 1;
	always @(posedge clk) c16_pal <= pal;
	reg [1:0] quiesce_r = 0; wire quiesce_s = quiesce_r[1]; reg ddr_idle = 0;
	reg tap_wr = 0, tap_rd = 0, tap_cycle = 0, tap_wrreq = 0, ioctl_wait = 0, dl = 0, ioctl_wr = 0;
	reg [24:0] ioctl_addr = 0, tap_play_addr = 0, tap_last_addr = 0; reg [7:0] ioctl_dout = 0;
	wire [7:0] tap_data; wire tap_data_ready; reg tap_wrfull = 0;
	wire DDRAM_RD, DDRAM_WE; wire [7:0] DDRAM_BE, DDRAM_BURSTCNT; wire [28:0] DDRAM_ADDR; wire [63:0] DDRAM_DIN;
	reg DDRAM_BUSY = 0, DDRAM_DOUT_READY = 0; reg [63:0] DDRAM_DOUT = 0;
	pll pll(.refclk(clk50), .rst(1'b0), .refclk_ntsc(clk50), .rst_ntsc(rst_ntsc), .ntsc(~c16_pal), .parked(quiesce_s),
		.ddr_idle(ddr_idle), .quiesce(quiesce), .outclk_0(clk), .outclk_1(vid), .outclk_2(), .locked(), .status());
	always @(posedge clk) begin
		quiesce_r <= {quiesce_r[0], quiesce};
		ddr_idle  <= quiesce_s & tap_data_ready & ~(tap_wr | tap_rd | tap_cycle | DDRAM_RD | DDRAM_WE);
	end
	reg reset = 1; initial #2500000 reset = 0;     // the shell's RESET: the client starts at its fall
	ddram ddram(.reset(reset), .DDRAM_CLK(clk), .DDRAM_BUSY(DDRAM_BUSY), .DDRAM_BURSTCNT(DDRAM_BURSTCNT), .DDRAM_ADDR(DDRAM_ADDR),
		.DDRAM_DOUT(DDRAM_DOUT), .DDRAM_DOUT_READY(DDRAM_DOUT_READY), .DDRAM_RD(DDRAM_RD), .DDRAM_DIN(DDRAM_DIN), .DDRAM_BE(DDRAM_BE),
		.DDRAM_WE(DDRAM_WE), .addr({3'd0, dl ? ioctl_addr : tap_play_addr}), .dout(tap_data), .din(ioctl_dout), .we(tap_wr), .rd(tap_rd),
		.ready(tap_data_ready), .dout64());
	always @(posedge clk) begin
		tap_wr <= 0;
		if (ioctl_wr) begin ioctl_wait <= 1; tap_wr <= 1; end
		else if (~tap_wr & ioctl_wait & tap_data_ready) ioctl_wait <= 0;
	end
	wire tap_loaded = tap_play_addr < tap_last_addr;
	always @(posedge clk) if (dl) begin tap_play_addr <= 0; tap_rd <= 0; tap_cycle <= 0; tap_wrreq <= 0; end
	else begin
		tap_rd <= 0; tap_wrreq <= 0;
		if (~tap_rd & ~tap_wrreq) begin
			if (tap_cycle) begin if (tap_data_ready) begin tap_play_addr <= tap_play_addr + 1'd1; tap_cycle <= 0; tap_wrreq <= 1; end end
			else if (~tap_wrfull & tap_loaded & ~quiesce_s) begin tap_rd <= 1; tap_cycle <= 1; end
		end
	end

	// ---- the link: a byte every 5 clocks, held by ioctl_wait two clocks after it is up
	function [7:0] pat(input integer n); pat = (n * 29 + n / 251) ^ 8'h5a; endfunction
	reg [1:0] wait_d = 0; integer gap = 0, sent = 0;
	always @(posedge clk) begin
		wait_d <= {wait_d[0], ioctl_wait | quiesce_s}; ioctl_wr <= 0;
		if (gap > 0) gap <= gap - 1;
		else if (dl && sent < BYTES && !wait_d[1] && !wait_d[0]) begin
			ioctl_wr <= 1; ioctl_addr <= sent; ioctl_dout <= pat(sent); sent <= sent + 1; gap <= 4;
		end
	end
	// ---- the memory: busy at random and in long runs, a read answered 14 to 77 clocks later whatever BUSY is
	reg [7:0] mem [0:BYTES+15]; integer i, k, lat = 0, run = 0, seed = SEED, both = 0; reg [28:0] ra;
	initial for (i = 0; i < BYTES + 16; i = i + 1) mem[i] = 8'hee;
	always @(posedge clk) begin
		if (run > 0) run <= run - 1; else begin DDRAM_BUSY <= $random(seed); run <= ($random(seed) & 15) == 0 ? 40 : 0; end
		DDRAM_DOUT_READY <= 0;
		if (!DDRAM_BUSY && DDRAM_WE) for (k = 0; k < 8; k = k + 1) if (DDRAM_BE[k]) mem[{DDRAM_ADDR[24:0], 3'd0} + k] <= DDRAM_DIN[k*8 +: 8];
		if (!DDRAM_BUSY && DDRAM_RD) begin ra <= DDRAM_ADDR; lat <= 14 + ($random(seed) & 63); if (lat != 0) both <= both + 1; end
		else if (lat > 0) begin
			lat <= lat - 1;
			if (lat == 1) begin DDRAM_DOUT_READY <= 1; for (k = 0; k < 8; k = k + 1) DDRAM_DOUT[k*8 +: 8] <= mem[{ra[24:0], 3'd0} + k]; end
		end
	end
	// ---- checks
	integer shorts = 0, moved = 0, owed = 0, wrong = 0, played = 0, longest = 0, q = 0, holes = 0; time e0 = 0, e1 = 0;
	always @(clk) begin if ($time > 2000000 && $time - e0 < 17000) shorts = shorts + 1; e0 = $time; end
	always @(vid) begin if ($time > 2000000 && $time - e1 < 8400) shorts = shorts + 1; e1 = $time; end
	always @(pll.sel) if ($time > 0) begin moved = moved + 1; if (tap_cycle | tap_rd | (lat != 0)) owed = owed + 1; end
	always @(posedge clk50) begin q = quiesce ? q + 1 : 0; if (q > longest) longest = q; end
	always @(posedge clk) begin
		tap_wrfull <= ($random(seed) & 7) != 0;
		if (tap_wrreq) begin played = played + 1; if (tap_data !== pat(tap_play_addr - 1)) wrong = wrong + 1; end
	end
	task change; begin @(posedge clk); #1 pal = ~pal; end endtask
	initial begin
		#3000000; @(posedge clk); #1 dl = 1; tap_last_addr = 0;
		fork
			wait (sent == BYTES);
			repeat (CHANGES) begin #(12000000 + ($unsigned($random(seed)) % 6000000)) change; end
		join
		repeat (400) @(posedge clk);
		wait (tap_data_ready); repeat (100) @(posedge clk);
		for (i = 0; i < BYTES; i = i + 1) if (mem[i] !== pat(i)) holes = holes + 1;
		#1 dl = 0; tap_last_addr = BYTES;
		fork
			wait (tap_play_addr == BYTES);
			repeat (CHANGES) begin #(12000000 + ($unsigned($random(seed)) % 6000000)) change; end
		join
		// three changes faster than a switch: the last one holds
		repeat (3) begin change; #1000000; end
		#40000000;
		$display("NTSC PLL %0d ps late: %0d switches, longest hold %0d cycles of 50 MHz, holes %0d, played %0d, wrong %0d, owed %0d, overlapping reads %0d, short pulses %0d",
			NTSC_START, moved, longest, holes, played, wrong, owed, both, shorts);
		if (holes == 0 && wrong == 0 && owed == 0 && both == 0 && shorts == 0 && played == BYTES && moved >= 2 * CHANGES && pll.sel === ~pal && longest < 900)
			$display("OK"); else $display("BAD");
		$finish;
	end
	initial begin #(64'd20000000000); $display("BAD: no end, sent %0d, played %0d", sent, played); $finish; end
endmodule
