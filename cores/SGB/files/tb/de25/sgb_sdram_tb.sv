// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/sgb_sdram.sh's bench: rtl/sdram.sv as the DE10 reads it (A) and de25/rtl/sdram_a5.sv (B), each on its own
// strict chip model, on one stimulus shaped as SGB.sv drives them; every read is checked where the core latches it.
`timescale 1ps/1ps
module sgb_sdram_tb;
parameter N    = 40000;  // SNES bus cycles to run
parameter T    = 11640;  // clk_mem, ps (PAL: 11746)
parameter PH   = 6747;   // B's SDRAM_CLK phase, ps
parameter LEN  = 0;      // SNES cycle, MCLK: 6, 8, 12, or 0 for a random mix
parameter GB   = 4;      // Game Boy clock, MCLK: 4, 5, 7, 9, or 0 for the SGB2 pattern (4 or 5)
parameter SLIP = 9;      // 1 in SLIP Game Boy machine cycles gets one MCLK more, so its phase slides
parameter SEED = 1;

reg clk = 0, clk_sys = 0, clk_ph = 0;
initial forever #(T/2) clk = ~clk;
initial begin #(T/2); forever begin clk_sys = 1; #(2*T); clk_sys = 0; #(2*T); end end
always @(clk) clk_ph <= #PH clk;

reg [31:0] seed = SEED;
function [31:0] rnd(input integer dummy); begin seed = seed * 32'd1664525 + 32'd1013904223; rnd = seed ^ (seed >> 16); end endfunction

reg init = 1;
reg reset_n = 0, dl = 0, dl_gb = 0, io_wr = 0;
reg [24:0] io_a = 0; reg [15:0] io_d = 0;
reg rfsh = 0, rom_rd = 0; reg [18:0] rom_a = 0;
reg gb_rd = 0; reg [22:0] gb_a = 0;
// SGB.sv's muxes
wire [24:0] ch0_addr = dl ? (dl_gb ? {2'b10, io_a[22:0]} : {6'd0, io_a[18:0]}) : {6'd0, rom_a};
wire        ch0_wr = dl & io_wr;
wire        ch0_rd = ~dl & (reset_n ? rom_rd : rfsh);
wire [24:0] ch1_addr = {2'b10, gb_a};

wire [15:0] A_dq, B_dq, A_q0, B_q0; wire [7:0] A_q1, B_q1;
wire [12:0] A_a, B_a; wire [1:0] A_ba, B_ba;
wire A_ml, A_mh, A_cs, A_we, A_ras, A_cas, A_clk, B_ml, B_mh, B_cs, B_we, B_ras, B_cas, B_clk;
sdram_de10 A (.SDRAM_DQ(A_dq), .SDRAM_A(A_a), .SDRAM_DQML(A_ml), .SDRAM_DQMH(A_mh), .SDRAM_BA(A_ba), .SDRAM_nCS(A_cs),
	.SDRAM_nWE(A_we), .SDRAM_nRAS(A_ras), .SDRAM_nCAS(A_cas), .SDRAM_CLK(A_clk), .SDRAM_CKE(), .init(1'b0), .clk(clk),
	.ch0_addr(ch0_addr), .ch0_rd(ch0_rd), .ch0_wr(ch0_wr), .ch0_word(dl), .ch0_din(io_d), .ch0_dout(A_q0), .ch0_busy(),
	.ch1_addr(ch1_addr), .ch1_rd(gb_rd), .ch1_wr(1'b0), .ch1_din(8'd0), .ch1_dout(A_q1), .ch1_busy(),
	.ch2_addr(25'd0), .ch2_rd(1'b0), .ch2_wr(1'b0), .ch2_din(8'd0), .ch2_dout(), .ch2_busy(), .refresh(1'b0));
sdram B (.SDRAM_DQ(B_dq), .SDRAM_A(B_a), .SDRAM_DQML(B_ml), .SDRAM_DQMH(B_mh), .SDRAM_BA(B_ba), .SDRAM_nCS(B_cs),
	.SDRAM_nWE(B_we), .SDRAM_nRAS(B_ras), .SDRAM_nCAS(B_cas), .SDRAM_CLK(B_clk), .SDRAM_CKE(), .init(init), .clk(clk),
	.clk_ph(clk_ph), .clk_sys(clk_sys),
	.ch0_addr(ch0_addr), .ch0_rd(ch0_rd), .ch0_wr(ch0_wr), .ch0_word(dl), .ch0_din(io_d), .ch0_dout(B_q0),
	.ch1_addr(ch1_addr), .ch1_rd(gb_rd), .ch1_dout(B_q1));
// the chip's clock pin is 1 ns after the FPGA's
reg A_cc = 0, B_cc = 0;
always @(A_clk) A_cc <= #1000 A_clk;
always @(B_clk) B_cc <= #1000 B_clk;
sgb_sdram_model #(.TCK(T), .SEED(SEED)) A_m (.clk(A_cc), .a(A_a), .ba(A_ba), .ncs(A_cs), .nras(A_ras), .ncas(A_cas),
	.nwe(A_we), .dqml(A_ml), .dqmh(A_mh), .dq(A_dq));
sgb_sdram_model #(.TCK(T), .SEED(SEED)) B_m (.clk(B_cc), .a(B_a), .ba(B_ba), .ncs(B_cs), .nras(B_ras), .ncas(B_cas),
	.nwe(B_we), .dqml(B_ml), .dqmh(B_mh), .dq(B_dq));

// what the core wrote: 2K words of each bank, the addresses spread over rows and columns
localparam AW = 11;
reg [15:0] ref0 [0:(1<<AW)-1], ref1 [0:(1<<AW)-1];
function [18:0] adr0(input [AW-1:0] x); adr0 = {x[AW-1:7], 7'd0, x[6:0], 1'b0} ^ 19'h15540; endfunction
function [22:0] adr1(input [AW-1:0] x); adr1 = {x[AW-1:7], 11'd0, x[6:0], 1'b0} ^ 23'h2A5500; endfunction

integer e_b0 = 0, e_a0 = 0, e_b1 = 0, e_a1 = 0, n0 = 0, n1 = 0, e_dma = 0, n_dma = 0, e_adma = 0, e_move = 0, e_lost = 0, e_new = 0;
time ref_last = 0, ref_max = 0;
always @(posedge B_cc) if (~init && {B_cs, B_ras, B_cas, B_we} == 4'b0001) begin
	if (ref_last != 0 && $time - ref_last > ref_max) ref_max = $time - ref_last;
	ref_last = $time;
end
// B's outputs move at M1 only: three clk before any clk_sys edge
time sys_e = 0;
always @(B_q0 or B_q1) if (sys_e != 0 && ($time - sys_e) != T) e_move = e_move + 1;
always @(posedge clk_sys) sys_e = $time;
// a request replaced before its ACTIVE
always @(negedge clk) if (B.ready && B.cap && ((B.p0 && B.e0) || (B.p1 && B.e1))) e_lost = e_lost + 1;

task ms; @(posedge clk_sys); endtask   // one MCLK; signals change 1 ps after the edge
integer i, k, len, nsn = 0; reg [AW-1:0] x, y;
reg run = 0, dma = 0;

initial begin
	for (i = 0; i < (1 << AW); i = i + 1) begin ref0[i] = 16'hx; ref1[i] = 16'hx; end
	repeat (20) ms; init <= #1 0;
	repeat (4600) ms; // B's 200 us
	// the Game Boy cartridge, then the BIOS, one word per 6 MCLK or more
	for (k = 0; k < 2; k = k + 1) begin
		dl <= #1 1; dl_gb <= #1 (k == 0);
		repeat (9) ms;
		for (i = 0; i < (1 << AW); i = i + 1) begin
			io_a <= #1 k ? {6'd0, adr0(i)} : {2'd0, adr1(i)}; io_d <= #1 rnd(0); io_wr <= #1 1; ms;
			io_wr <= #1 0;
			#2 if (k) ref0[i] = io_d; else ref1[i] = io_d;
			repeat (5 + ((rnd(0) & 31) == 0 ? rnd(0) & 63 : 0)) ms;
		end
		dl <= #1 0;
		// the core is still in reset: RFSH strobes one address
		repeat (400) begin rfsh <= #1 1; ms; rfsh <= #1 0; ms; ms; ms; end
	end
	reset_n <= #1 1; run = 1;
	wait (nsn >= N); run = 0;
	repeat (300) ms;
	dma = 1;
	wait (dma == 0);
	repeat (100) ms;
	// a new file over the words read last: the next read of the same address must give the new data
	for (k = 0; k < 16; k = k + 1) begin
		rom_a <= #1 adr0(k); rom_rd <= #1 1; gb_a <= #1 adr1(k); gb_rd <= #1 1; ms; rom_rd <= #1 0; repeat (6) ms; gb_rd <= #1 0; repeat (4) ms;
		dl <= #1 1;
		for (i = 0; i < 2; i = i + 1) begin
			dl_gb <= #1 (i == k[0]); #2 io_a <= dl_gb ? {2'd0, adr1(k)} : {6'd0, adr0(k)}; io_d <= rnd(0); ms;
			io_wr <= #1 1; ms; io_wr <= #1 0; if (dl_gb) ref1[k] = io_d; else ref0[k] = io_d; repeat (6) ms;
		end
		dl <= #1 0; ms;
		rom_rd <= #1 1; gb_rd <= #1 1; ms; rom_rd <= #1 0; repeat (6) ms; gb_rd <= #1 0;
		if (B_q0 !== ref0[k] || B_q1 !== ref1[k][7:0]) e_new = e_new + 1;
		repeat (4) ms;
	end
	if ($time - ref_last > ref_max) ref_max = $time - ref_last;
	$display("SNES cycle %0d, GB clock %0d, T %0d ps, SDRAM_CLK %0d ps: %0d BIOS reads, %0d ROM reads, %0d DMA bytes", LEN, GB, T, PH, n0, n1, n_dma);
	$display("wrong where the core latches: DE10 text ch0 %0d ch1 %0d; DE25 ch0 %0d ch1 %0d", e_a0, e_a1, e_b0, e_b1);
	$display("OAM DMA with the strobe held: DE10 text wrong %0d, DE25 wrong %0d of %0d", e_adma, e_dma, n_dma);
	$display("DE25: output moves off M1 %0d, requests replaced while waiting %0d, longest REFRESH gap %0d ns, old words after a new file %0d", e_move, e_lost, ref_max / 1000, e_new);
	A_m.report("DE10"); B_m.report("DE25");
	if (e_b0 == 0 && e_b1 == 0 && e_dma == 0 && e_move == 0 && e_lost == 0 && e_new == 0 && ref_max < 7812500 && ref_max > 0 && n0 > 100 && n1 > 100 &&
	    n_dma > 100 && B_m.v_trcd == 0 && B_m.v_trp == 0 && B_m.v_trp_ref == 0 && B_m.v_trc == 0 && B_m.v_trfc == 0 &&
	    B_m.v_trrd == 0 && B_m.v_setup == 0 && B_m.v_hold == 0 && B_m.v_noact == 0 && B_m.v_actopen == 0 &&
	    B_m.v_refopen == 0 && B_m.v_dqclash == 0 && B_m.n_mode == 1 && B_m.n_ref_pre_mrs == 8) $display("PASS");
	else $display("FAIL");
	$finish;
end

// the SNES bus: the address with the first strobe, the second three MCLK later, the data latched at the cycle's end
initial begin
	wait (run);
	while (run) begin
		len = LEN ? LEN : ((rnd(0) & 7) == 0 ? 12 : (rnd(0) & 1) ? 6 : 8);
		x = rnd(0);
		rom_a <= #1 adr0(x) | (rnd(0) & 1); rom_rd <= #1 1; ms;
		rom_rd <= #1 0; ms; ms;
		rom_rd <= #1 1; ms;
		rom_rd <= #1 0;
		repeat (len - 5) ms;
		#(4 * T - 5); // just before the edge the CPU latches on
		n0 = n0 + 1;
		if (B_q0[7:0] !== (rom_a[0] ? ref0[x][15:8] : ref0[x][7:0])) begin
			e_b0 = e_b0 + 1; if (e_b0 < 5) $display("ch0 %h: %h, not %h at %0t", rom_a, B_q0, ref0[x], $time); end
		if (A_q0[7:0] !== (rom_a[0] ? ref0[x][15:8] : ref0[x][7:0])) e_a0 = e_a0 + 1;
		ms; nsn = nsn + 1;
	end
end

// the Game Boy bus: the address, a clock later the strobe, a clock after that the opcode latch; four clocks a cycle
integer g, j;
task gclk(input integer extra);
	begin
		g = GB ? GB : 4 + ((rnd(0) % 5) == 0);
		repeat (g + extra) ms;
	end
endtask
task gclk_early; // a Game Boy clock less 5 ps
	begin
		g = GB ? GB : 4 + ((rnd(0) % 5) == 0);
		repeat (g - 1) ms;
		#(4 * T - 5);
	end
endtask
initial begin
	wait (run);
	while (run) begin
		y = rnd(0);
		gb_a <= #1 adr1(y) | (rnd(0) & 1);
		gclk((rnd(0) % SLIP) == 0);
		gb_rd <= #1 1;
		gclk_early;
		n1 = n1 + 1;
		if (B_q1 !== (gb_a[0] ? ref1[y][15:8] : ref1[y][7:0])) begin
			e_b1 = e_b1 + 1; if (e_b1 < 5) $display("ch1 %h: %h, not %h at %0t", gb_a, B_q1, ref1[y], $time); end
		if (A_q1 !== (gb_a[0] ? ref1[y][15:8] : ref1[y][7:0])) e_a1 = e_a1 + 1;
		ms;
		gclk(0);
		gb_rd <= #1 0;
		gclk(0);
	end
	// OAM DMA: the strobe stays high, the address steps every four clocks
	wait (dma);
	repeat (8) begin
		y = rnd(0);
		gb_a <= #1 adr1(y); gb_rd <= #1 1;
		for (j = 0; j < 160; j = j + 1) begin
			gclk(0); gclk(0); gclk(0); gclk_early;
			n_dma = n_dma + 1;
			if (B_q1 !== (gb_a[0] ? ref1[y][15:8] : ref1[y][7:0])) e_dma = e_dma + 1;
			if (A_q1 !== (gb_a[0] ? ref1[y][15:8] : ref1[y][7:0])) e_adma = e_adma + 1;
			ms;
			if (gb_a[0]) begin y = y + 1; gb_a <= #1 adr1(y); end
			else gb_a <= #1 gb_a | 23'd1;
		end
		gb_rd <= #1 0; gclk(0);
	end
	dma = 0;
end
endmodule
