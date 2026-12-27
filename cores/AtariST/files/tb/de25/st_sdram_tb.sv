// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.v as the DE25-Nano builds it, on a strict model of the board's IS42VM16320G-6 (CL2, burst of 4), in the
// core's frames: 12 clk_96, clk_8_en one clk_32 wide, requests from clk_32 registers. Run by st_sdram.sh. Every word is
// checked at the clk_32 edge the core reads it on (de25/NOTES.md, "SDRAM"): a late word fails even if it is right.
`timescale 1ps/1ps

module tb;
parameter TCK  = 10390;                        // clk_96
parameter PH   = 5195;                         // de25/core_up: SDRAM_CLK's phase
parameter LOCK = 0;                            // the model's NO_TRAS_LOCKOUT
parameter N    = 60000;                        // random frames
reg clk = 1; always #(TCK/2) clk = ~clk;
reg clk_sd = 0; always @(clk) clk_sd <= #PH clk;
reg init = 1;
wire [15:0] dq; wire [12:0] A; wire [1:0] BA, DM;
wire ncs, nwe, nras, ncas, sclk, ready;
reg         en8 = 0, req = 0, we = 0, rom_oe = 0;
reg  [23:0] addr = 0, rom_addr = 0;
reg  [15:0] din = 0;
reg   [1:0] ds = 0;
wire [63:0] q64; wire [15:0] q, rq;

sdram u (.sd_data(dq), .sd_addr(A), .sd_dqm(DM), .sd_ba(BA), .sd_cs(ncs), .sd_we(nwe), .sd_ras(nras), .sd_cas(ncas),
	.sd_clk(sclk), .clk_sd(clk_sd), .ready(ready), .init(init), .clk_96(clk), .clk_8_en(en8), .din(din), .dout64(q64),
	.dout(q), .addr(addr), .ds(ds), .req(req), .we(we), .rom_oe(rom_oe), .rom_addr(rom_addr), .rom_dout(rq));
st_sdram_model #(.TCK(TCK), .NO_TRAS_LOCKOUT(LOCK)) chip (.clk(sclk), .a(A), .ba(BA), .ncs(ncs), .nras(nras), .ncas(ncas),
	.nwe(nwe), .dqml(DM[0]), .dqmh(DM[1]), .dq(dq));

localparam NW = 256;                           // 64 groups of 4 words; the last 16 groups are the ROM
reg [23:0] ad [0:NW-1]; reg [15:0] sh [0:NW-1];
integer i, j, k, e, n, wrong = 0, reads = 0, roms = 0, kind, lastrom = -1, viol, seq = 0;
reg [23:0] g;
reg [15:0] s; reg [63:0] s64; reg [15:0] sr;

// one frame. Edge 0 is the clk_32 edge that raises clk_8_en; the controller takes the request at edge 4 (t 0) and we,
// ds at edge 6 (t 2). kind 0 nothing, 1 read, 2 write, 3 ROM read (with we high: a download on another slot)
task frame(input integer knd, input integer w, input [15:0] d, input [1:0] m); begin
	for(e = 0; e < 12; e = e + 1) begin
		@(posedge clk);
		if(e == 0) begin s = q; sr = rq; end                    // edge 12 of the frame before
		#1;
		if(e == 0) begin en8 = 1; check12; end
		if(e == 3) begin
			en8 = 0;
			// what the data register held at edge 15, three edges into this frame
			s64 = q64; check15;
			req = (knd == 1 || knd == 2); we = (knd == 2) || (knd == 3); rom_oe = (knd == 3);
			if(knd == 3) begin rom_addr = ad[w]; addr = $random; end else addr = ad[w];
			din = d; ds = m;
			pk = knd; pw = w; pe = sh[w];
			pe64 = {sh[(w & ~3) + 3], sh[(w & ~3) + 2], sh[(w & ~3) + 1], sh[w & ~3]};
		end
		if(e == 6) begin req = 0; din = $random; addr = $random; we = $random; ds = $random; end
	end
end endtask

// the frame before: its first word at its edge 12, all four at its edge 15
integer pk = 0, pw = 0, ck = 0;
reg [15:0] pe; reg [63:0] pe64, ce64;          // what it must read, taken when it was asked for
task check12; begin
	if(pk == 1) begin reads = reads + 1; if(s !== pe) wrong = wrong + 1; end
	if(pk == 3 && pw != lastrom) begin roms = roms + 1; if(sr !== pe) wrong = wrong + 1; end
	lastrom = (pk == 3) ? pw : (pk == 0) ? lastrom : -1;
	ck = pk; ce64 = pe64;
end endtask
task check15; begin
	if(ck == 1 && s64 !== ce64) wrong = wrong + 1;
	ck = 0;
end endtask

task put(input integer w, input [15:0] d, input [1:0] m); begin
	if(m[0]) sh[w][7:0]  = d[7:0];
	if(m[1]) sh[w][15:8] = d[15:8];
	frame(2, w, d, m);
end endtask

initial begin
	// groups anywhere in the 8M words the core addresses; the first 16 share one row, the next 16 one bank
	for(i = 0; i < NW; i = i + 4) begin
		g = {1'b0, 23'($random)}; g[1:0] = 0;
		if(i < 64)       g = {1'b0, 23'h12_3400} + i;
		else if(i < 128) g = {2'b00, 2'b10, 12'(i * 37), 8'(i)};
		for(j = 0; j < i; j = j + 4) if(g == ad[j]) g = g ^ 24'h15A5A4;
		for(j = 0; j < 4; j = j + 1) ad[i+j] = g + j;
	end
	repeat(30) @(posedge clk); #1 init = 0;
	n = 0; while(!ready) begin frame(0, 0, 0, 0); n = n + 1; end
	$display("start-up: %0d frames, %0d ns; refreshes between PRECHARGE and LOAD MODE %0d", n, $time/1000, chip.n_ref_pre_mrs);
	repeat(4) frame(0, 0, 0, 0);
	for(i = 0; i < NW; i = i + 1) put(i, $random, 2'b11);
	for(i = 0; i < NW; i = i + 1) frame(1, i, 0, 2'b11);
	for(n = 0; n < N; n = n + 1) begin
		k = $random & 15; j = $random & 255; if(j >= 192) j = j - 128;
		if(k < 6) frame(1, j, 0, $random);
		else if(k < 11) put(j, $random, $random);
		else if(k < 14) frame(3, 192 + ($random & 63), 0, 2'b11);
		else frame(0, 0, 0, 0);
	end
	for(i = 0; i < NW; i = i + 1) frame(1, i, 0, 2'b11);
	repeat(4) frame(0, 0, 0, 0);
	chip.report("chip");
	viol = chip.v_setup + chip.v_hold + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_tras +
	       chip.v_noact + chip.v_actopen + chip.v_refopen + chip.v_dqclash + chip.v_trcd;
	$display("frames read %0d, ROM %0d, wrong %0d, tRCD %0d, tRAS %0d, clash %0d, short-start %0d, all violations %0d",
		reads, roms, wrong, chip.v_trcd, chip.v_tras, chip.v_dqclash, (chip.n_ref_pre_mrs < 8) ? 8 - chip.n_ref_pre_mrs : 0, viol);
	if(wrong == 0 && viol == 0 && chip.n_ref_pre_mrs >= 8 && chip.n_mode == 1 && reads > N/3 && roms > N/12) $display("PASS");
	else $display("FAIL");
	$finish;
end
endmodule
