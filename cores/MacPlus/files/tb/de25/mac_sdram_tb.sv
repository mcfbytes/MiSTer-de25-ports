// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv on a strict model of the board's IS42VM16320G-6 (CL2, single words), in the core's frames: 8 clk_mem,
// clk8 from a two-bit phase counter on clk_sys, requests from clk_sys registers. Run by mac_sdram.sh. Every word is
// checked at E8, the clk_sys edge on which the core takes it (de25/NOTES.md, "SDRAM"), and must still be there at E9.
`timescale 1ps/1ps

module tb;
parameter TCK  = 15957;                        // clk_mem
parameter PH   = 11500;                        // de25/core_up: SDRAM_CLK's phase
parameter LOCK = 0;                            // the model's NO_TRAS_LOCKOUT
reg clk = 0; always begin #(TCK/2) clk = 1; #(TCK - TCK/2) clk = 0; end
reg clk_sd = 0; always @(clk) clk_sd <= #PH clk;
reg init = 1;
wire [15:0] dq; wire [12:0] A; wire [1:0] BA, DM;
wire ncs, nwe, nras, ncas, sclk, ready;
reg         clk8 = 0, oe = 0, we = 0;
reg  [23:0] addr = 0;
reg  [15:0] din = 0;
reg   [1:0] ds = 0;
wire [15:0] q;

sdram u (.sd_data(dq), .sd_addr(A), .sd_dqm(DM), .sd_ba(BA), .sd_cs(ncs), .sd_we(nwe), .sd_ras(nras), .sd_cas(ncas),
	.sd_clk(sclk), .clk_sd(clk_sd), .ready(ready), .init(init), .clk_64(clk), .clk_8(clk8), .din(din), .dout(q),
	.addr(addr), .ds(ds), .oe(oe), .we(we));
mac_sdram_model #(.TCK(TCK), .NO_TRAS_LOCKOUT(LOCK)) chip (.clk(sclk), .a(A), .ba(BA), .ncs(ncs), .nras(nras), .ncas(ncas),
	.nwe(nwe), .dqml(DM[0]), .dqmh(DM[1]), .dq(dq));

localparam NW = 256;
reg [23:0] ad [0:NW-1]; reg [15:0] sh [0:NW-1];
integer both = 0;                              // times the FPGA and the chip begin to drive the data pins together
wire fight = u.dq_oe && chip.dq_oe;
always @(posedge fight) both = both + 1;
integer i, j, k, e, n, wrong = 0, reads = 0, viol;
reg [23:0] g;
reg [15:0] s8, s9;

// one frame: kind 0 nothing (a refresh), 1 read, 2 write. The request leaves clk_sys at E0; a write's data and strobes
// may follow at E2, as the CPU's do; the controller takes them at E3.
integer pk = 0; reg [15:0] pe;
task frame(input integer knd, input integer w, input [15:0] d, input [1:0] m); begin
	for(e = 0; e < 8; e = e + 1) begin
		@(posedge clk);
		if(e == 0) s8 = q;
		if(e == 1) begin
			s9 = q;
			if(pk == 1) begin reads = reads + 1; if(s8 !== pe || s9 !== pe) wrong = wrong + 1; end
			pk = knd; pe = sh[w];
		end
		#1;
		if(e == 0) begin
			clk8 = 1; oe = (knd == 1); we = (knd == 2); addr = ad[w];
			din = $random; ds = $random;
		end
		if(e == 2) begin din = d; ds = m; end
		if(e == 4) begin clk8 = 0; din = $random; ds = $random; end
	end
end endtask

task put(input integer w, input [15:0] d, input [1:0] m); begin
	if(m[0]) sh[w][7:0]  = d[7:0];
	if(m[1]) sh[w][15:8] = d[15:8];
	frame(2, w, d, m);
end endtask

initial begin
	// the first 32 in one row, 32 in one bank, the rest anywhere in the 8M words of the map
	for(i = 0; i < NW; i = i + 1) begin
		g = {1'b0, 23'($random)};
		if(i < 32)      g = 24'h12_3400 + i;
		else if(i < 64) g = {2'b00, 2'b10, 12'(i * 37), 8'(i)};
		for(j = 0; j < i; j = j + 1) if(g == ad[j]) begin g = g + 24'h1003; j = -1; end
		ad[i] = g & 24'h7F_FFFF;
	end
	repeat(30) @(posedge clk); #1 init = 0;
	n = 0; while(!ready && n < 4000) begin frame(0, 0, 0, 0); n = n + 1; end
	$display("start-up: %0d frames, %0d ns; refreshes between PRECHARGE and LOAD MODE %0d", n, $time/1000, chip.n_ref_pre_mrs);
	for(i = 0; i < NW; i = i + 1) put(i, $random, 2'b11);
	for(i = 0; i < NW; i = i + 1) frame(1, i, 0, 2'b11);
	for(n = 0; n < 60000; n = n + 1) begin
		k = $random & 15; j = $random & (NW-1); if(k[0]) j = j & 63;
		if(k < 7)       frame(1, j, 0, $random);
		else if(k < 13) put(j, $random, $random);
		else            frame(0, 0, 0, 0);
	end
	for(i = 0; i < NW; i = i + 1) frame(1, i, 0, 2'b11);
	repeat(4) frame(0, 0, 0, 0);
	chip.report("chip");
	viol = chip.v_setup + chip.v_hold + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_tras +
	       chip.v_noact + chip.v_actopen + chip.v_refopen + chip.v_dqclash + chip.v_trcd;
	$display("reads %0d, wrong %0d, tRCD %0d, clash %0d, short-start %0d, both-drive %0d, all violations %0d",
		reads, wrong, chip.v_trcd, chip.v_dqclash, (chip.n_ref_pre_mrs < 8) ? 8 - chip.n_ref_pre_mrs : 0, both, viol);
	if(wrong == 0 && both == 0 && viol == 0 && chip.n_ref_pre_mrs >= 8 && chip.n_mode == 1 && reads > 20000) $display("PASS");
	else $display("FAIL");
	$finish(0);
end
endmodule
