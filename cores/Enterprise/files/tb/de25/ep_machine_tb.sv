// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core, `emu`, with a Z80 program of our own (tb/de25/ep_machine.py) for tb/de25/ep_machine.sh: built once from the
// DE10's text and once from the DE25's. It prints what the program reports, the sum of a still picture, and how much was seen.
// hps_io is a stand-in under the real header: two disk images, keys, joysticks. The DE25's SDRAM is the strict chip model.
`timescale 1ps/1ps
module ep_machine_tb;
reg clk50 = 0; always #10000 clk50 = ~clk50;
tri [15:0] dq; wire [12:0] a; wire [1:0] ba; wire dqml, dqmh, ncs, nwe, nras, ncas, sdck;
wire vclk, ce, hs, vs, de; wire [7:0] r, g, b; wire [15:0] al, ar; tri [3:0] adc;
emu emu(.CLK_50M(clk50), .RESET(1'b0),
`ifdef MISTER_DE25
	.PLL_REFCLK(clk50), .PLL_REFRST(1'b0),
`endif
	.HPS_BUS(), .CLK_VIDEO(vclk), .CE_PIXEL(ce), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .AUDIO_L(al), .AUDIO_R(ar), .ADC_BUS(adc), .OSD_STATUS(1'b0),
	.SDRAM_CLK(sdck), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQ(dq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs),
	.SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nWE(nwe));
// the board's clock and data paths, as one delay in the clock
reg ck = 0;
`ifdef MISTER_DE25
always @(sdck) ck <= #3500 sdck;
ep_sdram_model #(.REF_GAP(7810000)) chip(
`else
always @(sdck) ck <= #1000 sdck;
ep_sdram_model #(.T_AC(5000)) chip(
`endif
	.clk(ck), .cs_n(ncs), .ras_n(nras), .cas_n(ncas), .we_n(nwe), .ba(ba), .a(a), .dqm({dqmh, dqml}), .dq(dq));

// what the program says at port 70h
wire rep = !emu.ep.iorq && !emu.ep.wr && emu.ep.a[7:0] == 8'h70; reg repd = 0, rstd = 0; integer nrep = 0; reg fin = 0;
always @(posedge emu.clock32) begin
	repd <= rep; rstd <= emu.reset;
	if (rstd && !emu.reset) begin nrep = 0; $display("RESET"); end      // the core resets itself 1.04 s after power-on
	if (rep && !repd) begin nrep = nrep + 1; $display("R %0d %h", nrep, emu.ep.q); if (emu.ep.q == 8'hE0 && nrep > 60) fin <= 1; end
end
// the picture: a sum of each frame, the colours seen, the number of lit points
reg vsd = 0; reg [63:0] h = 0; integer lit = 0, pix = 0, k, frames = 0, still = 0; reg [255:0] col = 0; integer ncol;
always @(posedge vclk) if (ce) begin
	vsd <= vs;
	h = h * 64'h100000001B3 + {37'd0, hs, vs, de, r, g, b};
	if (de) begin pix = pix + 1; if (|{r, g, b}) lit = lit + 1; col[{r[7:5], g[7:5], b[7:6]}] = 1; end
	if (vs && !vsd) begin
		frames = frames + 1;
		if (fin) still = still + 1;
		if (still > 1) begin
			ncol = 0; for (k = 0; k < 256; k = k + 1) ncol = ncol + 32'(col[k]);
			$display("FRAME %h points %0d lit %0d colours %0d", h, pix, lit, ncol);
		end
		if (still == 3) finish_;
		h = 0; lit = 0; pix = 0; col = 0;
	end
end
integer steps = 0; reg [15:0] ald = 0; always @(posedge emu.clock32) begin ald <= al; if (al != ald) steps = steps + 1; end
task finish_; begin
	$display("SEEN frames %0d, reports %0d, sound steps %0d, blocks %0d %0d read, %0d written", frames, nrep, steps, emu.hps_io.nr0, emu.hps_io.nr1, emu.hps_io.nw);
`ifdef MISTER_DE25
	$display("CHIPSUM %0d errors, %0d reads, %0d writes, longest refresh gap %0d ns", chip.errors, chip.reads, chip.writes, chip.worst / 1000);
`endif
	$display("END"); $finish;
end endtask
integer limit = 2800;
initial begin void'($value$plusargs("LIMIT=%d", limit)); repeat (limit) #1000000000; $display("no end after %0d ms", limit); finish_; end
endmodule

`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0 = 0, output reg outclk_1 = 0, output reg outclk_2 = 0, output reg locked = 0);
integer s = 0;
always begin #5208; s = s == 5 ? 0 : s + 1; if (s == 0) begin outclk_0 = 1; outclk_1 = 1; end else begin if (s == 3) outclk_0 = 0; outclk_1 = ~s[0]; end end
initial begin #(5208 * 8 + 5885); forever begin outclk_2 = 1; #5208 outclk_2 = 0; #5208; end end
initial begin #3000000 locked = 1; end
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output reg outclk_0 = 0, output reg locked = 0);
always #8780 outclk_0 = ~outclk_0;
initial begin #2000000 locked = 1; end
endmodule
module de25_clkgate(input wire inclk, input wire ena, output wire outclk);
reg e = 0; always @(negedge inclk) e <= ena; assign outclk = inclk & e;
endmodule
`else
module pll32(input wire refclk, input wire rst, output reg outclk_0 = 0, output reg outclk_1 = 0, output wire outclk_2, output reg locked = 0);
integer s = 0;
always begin #7812; s = s == 3 ? 0 : s + 1; outclk_1 = ~s[0]; outclk_0 = s < 2; end
assign outclk_2 = ~outclk_1;
initial begin #3000000 locked = 1; end
endmodule
module pll(input wire refclk, input wire rst, output reg outclk_0 = 0, output reg locked = 0);
always #8780 outclk_0 = ~outclk_0;
initial begin #2000000 locked = 1; end
endmodule
`endif
