// SPDX-License-Identifier: GPL-3.0-or-later
// The Saturn core's SDRAM controller (de25/rtl/sdram1_a5.sv) behind its clock switch (pll.sv), with VDP2 and the sound chip
// as they launch and take their data, against strict SDRAM models (sat_sdram.sh). RT is the board's round trip.
`timescale 1ps/1ps
module sat_sdram_tb;
parameter integer RT = 3500, MS = 4, SWITCH = 1;
`ifdef UPSTREAM
localparam UP = 1;
`else
localparam UP = 0;
`endif
integer errs = 0, seed = 11, n_dot = 0, n_snd = 0, n_sw = 0, i;
task bad(input [8*48-1:0] s); begin errs = errs + 1; if (errs <= 20) $display("FAIL %0s at %0t", s, $time); end endtask
reg clk50 = 0, rst_br = 1, pal = 0, dotsel = 0; always #10000 clk50 = ~clk50;
wire quiesce, clk_sys, clk_ram, clk_sdr, parked; wire [1:0] rate; wire [7:0] status; wire [2:0] dph;
pll pll(.refclk(clk50), .refclk_br(clk50), .rst_br(rst_br), .pal(pal), .dotsel(dotsel), .parked(parked), .stop_at(dph == 3'd0),
	.quiesce(quiesce), .outclk_0(clk_sys), .outclk_1(clk_ram), .outclk_2(clk_sdr), .rate(rate), .locked(), .status(status));

wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nCS, nWE, nRAS, nCAS, SCLK, DQML, DQMH;
reg init = 0; reg dce = 0;
reg [18:1] va0 = 0, va1 = 0, vb0 = 0, vb1 = 0; reg [63:0] din = 0; reg [7:0] wra = 0, wrb = 0; reg rda = 0, rdb = 0;
wire [31:0] qa0, qa1, qb0, qb1;
reg [18:1] sa = 0; reg [15:0] sd = 0; reg [1:0] swe = 0; reg srd = 0, scs = 0; wire [15:0] sq; wire srdy;
sdram1 #(.TV(9), .TS(7)) dut(.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE),
	.SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(SCLK), .SDRAM_CKE(), .init(init), .clk(clk_ram), .clk_sdr(clk_sdr), .clk_sys(clk_sys),
	.sync(dce), .quiesce(quiesce), .parked(parked), .dot_phase(dph),
	.addr_a0(va0[17:1]), .addr_a1(va1[16:1]), .din_a(din), .wr_a(wra), .rd_a(rda), .dout_a0(qa0), .dout_a1(qa1),
	.addr_b0(vb0[17:1]), .addr_b1(vb1[16:1]), .din_b(din), .wr_b(wrb), .rd_b(rdb), .dout_b0(qb0), .dout_b1(qb1),
	.ch2addr({1'b0, sa}), .ch2din(sd), .ch2wr(swe & {2{scs}}), .ch2rd(srd & scs), .ch2dout(sq), .ch2rdy(srdy));

wire [15:0] q0, q1; wire e0, e1;
sat_sdram_model #(.CHIP(0), .BL(2), .RT(RT)) c0(.clk(SCLK), .cs(nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(BA), .a(A), .dqm({DQMH, DQML}), .d(DQ), .q(q0), .q_en(e0));
sat_sdram_model #(.CHIP(1), .BL(2), .RT(RT)) c1(.clk(SCLK), .cs(nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(BA), .a(A), .dqm({DQMH, DQML}), .d(DQ), .q(q1), .q_en(e1));
`ifndef UPSTREAM
assign DQ = e0 ? q0 : 16'hzzzz, DQ = e1 ? q1 : 16'hzzzz;
always @(dut.dq_oe, e0, e1) #1 if ((dut.dq_oe && (e0 || e1)) || (e0 && e1)) bad("two drivers on the bus");
`endif

// ---- VDP2: DOT_CE_R every eighth clk_sys; requests four edges on, data taken two dots after ----
reg [15:0] vm [0:(1<<18)-1];       // {side, half, addr[16:1]}
reg [15:0] sm [0:(1<<18)-1];
reg [2:0] dc = 0; reg [127:0] ex1 = 0, ex2 = 0, hold = 0; reg [3:0] kn1 = 0, kn2 = 0, know = 0; reg live = 0, tight = 0; integer m, mix = 0;
reg [16:1] base; reg [63:0] r64;
function [31:0] two(input [1:0] b, input [16:1] a); two = {vm[{b, a}], vm[{b, a ^ 16'd1}]}; endfunction
always @(posedge clk_sys) begin
	dc <= dc + 1'd1; dce <= (dc == 3'd6);
	if (dc == 3'd7) begin                        // t = 0: DOT_CE_R's edge
		if (live) begin
			if (kn2[0] && qa0 !== ex2[127:96]) bad("VRAM A0 data"); if (kn2[1] && qa1 !== ex2[95:64]) bad("VRAM A1 data");
			if (kn2[2] && qb0 !== ex2[63:32])  bad("VRAM B0 data"); if (kn2[3] && qb1 !== ex2[31:0])  bad("VRAM B1 data");
		end
		ex2 = ex1; kn2 = kn1;
	end
	if (dc == 3'd3) begin                        // t = 8: the request
		if (n_dot % 500 == 0) mix = $urandom(seed) % 4;
		base = $urandom(seed); if ($urandom(seed) % 2 || tight) base = base & 16'h0c0f;
		va0 = {2'b00, base}; base = $urandom(seed) & (tight ? 16'h0c0f : 16'hffff); va1 = {2'b01, base}; base = $urandom(seed); if (tight) base = base & 16'h0c0f; vb0 = {2'b00, base}; vb1 = {2'b01, base ^ 16'h0401};
		if ($urandom(seed) % 3 == 0) begin va1[16:1] = va0[16:1]; vb0[16:1] = va0[16:1]; end
		rda = (mix != 3) && ($urandom(seed) % 8 != 0); rdb = (mix != 3) && ($urandom(seed) % 8 != 0); wra = 0; wrb = 0; din = {$urandom(seed), $urandom(seed)};
		m = $urandom(seed) % 100;
		if (m < (mix == 0 ? 0 : mix == 1 ? 60 : 25)) begin
			va0[17] = $urandom(seed); vb0[17] = $urandom(seed);
			if ($urandom(seed) % 2) begin wra = $urandom(seed); if (!wra) wra = 8'hff; end else begin wrb = $urandom(seed); if (!wrb) wrb = 8'hff; end
		end
		if (!live) begin wra = 0; wrb = 0; end
		if (rda && !wra) begin hold[127:96] = two(2'b00, va0[16:1]); hold[95:64] = two(2'b01, va1[16:1]); know[1:0] = 2'b11; end
		if (rdb && !wrb) begin hold[63:32] = two(2'b10, vb0[16:1]); hold[31:0] = two(2'b11, vb1[16:1]); know[3:2] = 2'b11; end
		if (!live) know = 0;
`ifdef UPSTREAM
		// upstream loads B's output from the undriven bus in a dot that writes B and reads A; VDP2 does not use it then
		if (wrb && rda) know[3:2] = 0;
`endif
		for (i = 0; i < 4; i = i + 1) begin
			if (wra[7-2*i]) vm[{1'b0, va0[17:3], i[1:0]}][15:8] = din[63-16*i -: 8];
			if (wra[6-2*i]) vm[{1'b0, va0[17:3], i[1:0]}][7:0]  = din[55-16*i -: 8];
			if (wrb[7-2*i]) vm[{1'b1, vb0[17:3], i[1:0]}][15:8] = din[63-16*i -: 8];
			if (wrb[6-2*i]) vm[{1'b1, vb0[17:3], i[1:0]}][7:0]  = din[55-16*i -: 8];
		end
		ex1 = hold; kn1 = know; n_dot = n_dot + 1;
	end
end

// ---- the sound chip: SCSP.sv's memory cycle on its 22.5792 MHz enable (CEGen on clk_sys) ----
reg [31:0] acc = 0; reg [1:0] rate_q = 0, rate_q2 = 0; reg ce2 = 0, sdv = 0, cdiv = 0; reg [2:0] cyc = 0; reg mst = 0, busy = 0; reg [2:0] dev = 0, dlat = 0; reg [15:0] sx = 0, sxl = 0; integer kd;
real FS [0:3]; wire sce = ce2 & sdv; wire c0ce = ~cyc[0] & cdiv & sce, c1ce = cyc[0] & cdiv & sce;
initial begin FS[0] = 53750000; FS[1] = 57272727; FS[2] = 53375000; FS[3] = 56875000; end
always @(posedge clk_sys) begin
	// Saturn.sv: the enable's own rate follows the switch, with one cycle left out
	rate_q <= rate; rate_q2 <= rate_q; ce2 <= 0;
	if (rate_q == rate_q2) begin
		if (acc + 45158400 >= FS[rate_q]) begin acc <= acc + 45158400 - $rtoi(FS[rate_q]); ce2 <= 1; end else acc <= acc + 45158400;
	end
	if (ce2) sdv <= ~sdv; if (sce) begin cdiv <= ~cdiv; if (cdiv) cyc <= cyc + 1'd1; end
	mst <= c1ce;
	if (c0ce && dlat == 1 && live) begin if (sq !== sxl) bad("sound data"); n_snd = n_snd + 1; end
	if (c1ce) begin dlat <= dev; sxl <= sx; end
	if (mst && !busy) begin
		kd = $urandom(seed) % 10; busy <= 1; scs <= 1; sa = $urandom(seed); if (kd[0] || tight) sa = sa & 18'h30c03; sd = $urandom(seed); swe <= 0; srd <= 0; dev <= 0;
		if (!live || kd == 9) begin busy <= 0; scs <= 0; end
		else if (kd < 6) begin srd <= 1; sx <= sm[sa]; dev <= 1; end
		else begin swe <= 2'd1 + kd % 3; if ((2'd1 + kd % 3) & 1) sm[sa][7:0] = sd[7:0]; if ((2'd1 + kd % 3) & 2) sm[sa][15:8] = sd[15:8]; end
	end
	else if (busy && c1ce) begin busy <= 0; scs <= 0; swe <= 0; srd <= 0; end
end

integer t; time old;
initial begin #(64'd1000000000 * MS + 64'd1000000000); $display("FAIL sat_sdram did not finish: %0d dots, %0d sound reads, %0d rate changes, parked %b", n_dot, n_snd, n_sw, dut.parked); $finish(0); end
initial begin
	for (i = 0; i < (1 << 18); i = i + 1) begin vm[i] = i * 40503 ^ (i >> 7); sm[i] = i * 30011 ^ (i >> 5); c0.mem[i] = vm[i]; c1.mem[i] = sm[i]; end
`ifdef UPSTREAM
	for (i = 0; i < (1 << 18); i = i + 1) begin dut.m[i[17] ? {3'b010, i[16:0]} : {3'b000, i[16:0]}] = vm[i]; dut.m[{2'b10, i[17:0]}] = sm[i]; end
`endif
	#500000 rst_br = 0; wait (dut.ready); repeat (50) @(posedge clk_sys); live = 1;
	for (t = 0; t < MS * 20; t = t + 1) begin
		#(40000000 + $urandom(seed) % 10000000);
		if (SWITCH) begin {pal, dotsel} = $urandom(seed); n_sw = n_sw + 1; end
	end
	if (!UP) begin
	// a reset of the core: upstream's controller starts its chips again
	live = 0; repeat (100) @(posedge clk_sys); init = 1; #1000000 init = 0; #100000 wait (dut.ready); repeat (100) @(posedge clk_sys); live = 1;
	// few rows in use for 700 us: the controller itself must keep the others
	tight = 1; #700000000;
	old = $time; for (i = 0; i < 256; i = i + 1) begin if (c0.last_row[i] < old) old = c0.last_row[i]; end
	if ($time - old > 64'd600000000) bad("a video row was not refreshed");
	old = $time; for (i = 0; i < 256; i = i + 1) begin if (c1.last_row[i] < old) old = c1.last_row[i]; end
	if ($time - old > 64'd600000000) bad("a sound row was not refreshed");
	if (c0.mrs != 2 || c1.mrs != 2 || c0.refs != 16 || c1.refs != 16) bad("initialisation count");
	errs = errs + c0.errors + c1.errors;
	end
	if (errs == 0) $display("PASS %0s RT %0d ps: %0d dots, %0d sound reads, %0d rate changes", UP ? "upstream's controller," : "sat_sdram", RT, n_dot, n_snd, n_sw);
	else $display("FAIL sat_sdram RT %0d ps: %0d errors", RT, errs);
	$finish(0);
end
endmodule
