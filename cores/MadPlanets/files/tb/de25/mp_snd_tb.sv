// SPDX-License-Identifier: GPL-3.0-or-later
// The sound board alone beside upstream's, for a longer time than mp_lock_tb.sv has: speech and DAC on every clock of clk_sys.
// First the table of de25/rtl/votrax_sound_a5.vhd against upstream's division, for all 256 values of the speech clock's latch.
//   +ms=N  milliseconds of sound (default 1000)
`timescale 1ns/1ps
module up_pll(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3); endmodule
module up_hps_io #(parameter CONF_STR = "") (input clk_sys, inout [45:0] HPS_BUS, input [7:0] x); endmodule
module mp_snd_tb;
reg clk = 0; always #12.5 clk = ~clk;
reg rst = 1, ce_p = 0, sck = 0, ri = 0; reg [24:0] n = 0; reg [17:0] ra = 0; reg [7:0] rd = 0; reg [5:0] ip = 0;
always @(negedge clk) begin                                // the enable foretells the edge at which sound_clk rises
	ce_p = n + 26'd715909 >= 32000000;
end
always @(posedge clk) begin sck <= ce_p; n <= ce_p ? 25'(n + 26'd715909 - 26'd32000000) : 25'(n + 715909); end
wire [15:0] v0, d0, v1, d1;
ma216_board    a(.clk_sys(clk), .CE_P(ce_p), .CE_N(sck), .reset(rst), .IP2720(ip), .audio_votrax(v0), .audio_dac(d0),
	.rom_init(ri), .rom_init_address(ra), .rom_init_data(rd));
up_ma216_board b(.clk_sys(clk), .clk(sck), .reset(rst), .IP2720(ip), .audio_votrax(v1), .audio_dac(d1),
	.rom_init(ri), .rom_init_address(ra), .rom_init_data(rd));
reg [7:0] dac = 0; reg srst = 0; wire [15:0] s0, s1;
VotraxSound    ta(.clk(clk), .reset_n(srst), .phoneme(6'd0), .inflection(2'd0), .stb(1'b0), .ar(), .clk_dac(dac), .audio_out(s0), .audio_valid());
up_VotraxSound tb(.clk(clk), .reset_n(srst), .phoneme(6'd0), .inflection(2'd0), .stb(1'b0), .ar(), .clk_dac(dac), .audio_out(s1), .audio_valid());
integer bad = 0, tab = 0, mv = 0, md = 0, ph = 0, ms = 1000, fd; longint t = 0; reg [15:0] vd = 0, dd = 0; reg st = 0;
bit go = 0;
always @(posedge clk) if (go) begin
	if (v0 !== v1 || d0 !== d1 || a.U14_AR !== b.U14_AR || a.AB !== b.AB) begin if (bad == 0) $display("first difference at clock %0d: %h %h, %h %h", t, v0, v1, d0, d1); bad++; end
	vd <= v0; dd <= d0; st <= a.stb; t <= t + 1;
	if (v0 != vd) mv++; if (d0 != dd) md++; if (a.stb & ~st) ph++;
end
initial begin
	void'($value$plusargs("ms=%d", ms));
	repeat (10) @(negedge clk); srst = 1;
	for (int i = 0; i < 256; i++) begin dac = i; repeat (4) @(negedge clk); if (ta.inc_sc01 !== tb.inc_sc01 || ta.inc_sc01 == 0) tab++; end
	srst = 0;
	fd = $fopen("rom.bin", "rb"); void'($fseek(fd, 32'h1C000, 0));
	for (int i = 32'h1C000; i < 32'h1D000; i++) begin ra = i; rd = $fgetc(fd); ri = 1; repeat (2) @(negedge clk); end
	ri = 0; repeat (100) @(negedge clk); rst = 0; repeat (100) @(negedge clk); go = 1;
	for (int i = 0; i < ms * 4; i++) begin ip = $urandom; repeat (10000) @(negedge clk); end
	$display("speech clock's table: %0d of 256 values wrong", tab);
	$display("%0d clocks, %0d phonemes, speech changed %0d times, DAC %0d times, %0d clocks differ", t, ph, mv, md, bad);
	$display("%s: mp_snd", (bad == 0 && tab == 0 && mv > 1000 && md > 1000 && ph > 5) ? "PASS" : "FAIL"); $finish;
end
endmodule
