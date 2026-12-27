// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv on the strict chip model beside upstream's rtl/sdram.sv on a lenient one (tb/de25/md_sdram.sh).
// Port 1 is the cartridge bus, port 2 the SVP: its fetch loop is SVP.vhd's (request, ack seen on clk_sys, CE every
// second clock), run on each controller by itself, so the count of fetches is the SSP's speed.
`timescale 1ps/1ps
module md_sdram_tb;
parameter integer T = 9312, P = 6200;       // clk_ram's period and the chip clock's phase
parameter integer DC = 2300, DI = 3000;     // command against clock; clock out, chip to FPGA and in, together
parameter integer SEED = 1, N = 8000;       // port 1 accesses in the main run
parameter integer MING = 32, SVP = 1;       // the least spacing of port 1 requests, clk_ram; the SVP running
parameter integer NDL = 400, PARKS = 12;
parameter integer REFCL = 2;

integer seed = SEED;
reg clk = 0, clk_sys = 0;
initial forever begin #(T/2) clk = 1; #(T - T/2) clk = 0; end
always @(posedge clk) clk_sys = ~clk_sys;
reg clk_ph = 0; always @(clk) clk_ph <= #(P) clk;      // a transport delay: P can be more than half a clock

reg init = 1, quiesce = 0;
wire parked;
reg [24:1] a0 = 0, a1 = 0;
reg [15:0] d0 = 0, d1 = 0;
reg        wl1 = 0, wh1 = 0;
integer    fails = 0;

function [24:1] addr(input integer x); addr = {x[15:14], 2'b00, x[13], 3'b000, x[12:9], 3'b000, x[8:0]}; endfunction
function [15:0] w0(input [24:1] a); w0 = a[16:1] ^ {a[24:17], 8'h5a}; endfunction

// ---- the two sides
genvar g;
generate for (g = 0; g < 2; g = g + 1) begin : s
	wire [15:0] dq, dqc, q0, q1, q2;
	wire [12:0] sa; wire [1:0] sba; wire dl, dh, cs, we, ras, cas, k0, k1, k2;
	reg  r0 = 0, r1 = 0, r2 = 0;
	reg  [24:1] a2 = 0;
	wire oe;
	wire [15:0] o;
	if (g == 0) begin : u
		assign oe = (d.dq_r !== 16'hzzzz);
		assign o = d.dq_r;
		sdram_de10 d(.SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dl), .SDRAM_DQMH(dh), .SDRAM_BA(sba), .SDRAM_nCS(cs),
			.SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(), .init(init), .clk(clk),
			.addr0(a0), .wrl0(1'b1), .wrh0(1'b1), .din0(d0), .dout0(q0), .req0(r0), .ack0(k0),
			.addr1(a1), .wrl1(wl1), .wrh1(wh1), .din1(d1), .dout1(q1), .req1(r1), .ack1(k1),
			.addr2(a2), .wrl2(1'b0), .wrh2(1'b0), .din2(16'd0), .dout2(q2), .req2(r2), .ack2(k2));
	end else begin : u
		assign oe = d.dq_oe;
		assign o = d.dq_o;
		sdram #(.INIT_WAIT(21600)) d(.SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dl), .SDRAM_DQMH(dh), .SDRAM_BA(sba), .SDRAM_nCS(cs),
			.SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(), .init(init), .clk(clk),
			.clk_ph(clk), .quiesce(quiesce), .parked(parked),
			.addr0(a0), .wrl0(1'b1), .wrh0(1'b1), .din0(d0), .dout0(q0), .req0(r0), .ack0(k0),
			.addr1(a1), .wrl1(wl1), .wrh1(wh1), .din1(d1), .dout1(q1), .req1(r1), .ack1(k1),
			.addr2(a2), .wrl2(1'b0), .wrh2(1'b0), .din2(16'd0), .dout2(q2), .req2(r2), .ack2(k2));
	end
	wire [12:0] ca; wire [1:0] cb; wire cdl, cdh, ccs, cwe, cras, ccas;
	assign #(DC) {ca, cb, cdl, cdh, ccs, cwe, cras, ccas} = {sa, sba, dl, dh, cs, we, ras, cas};
	assign #(DC) dqc = oe ? o : 16'hzzzz;
	if (g == 0) begin : m
		md_sdram_model #(.CL(REFCL), .NAME("BENCH reference "), .T_CK(0), .T_RAS(0), .T_RFC(0), .T_RC(0), .T_RP(0), .T_WR(0), .T_PWR(0), .STRICT_INIT(0), .REF_AVG(9000000),
			.T_AC(5000)) c(.clk(clk_ph), .cs_n(ccs), .ras_n(cras), .cas_n(ccas), .we_n(cwe), .ba(cb), .a(ca), .dqm({cdh, cdl}), .dq(dqc));
	end else begin : m
		md_sdram_model #(.CL(3)) c(.clk(clk_ph), .cs_n(ccs), .ras_n(cras), .cas_n(ccas), .we_n(cwe), .ba(cb), .a(ca), .dqm({cdh, cdl}), .dq(dqc));
	end
	reg [15:0] dqb = 16'hzzzz;               // a transport delay: a valid window can be shorter than DI
	always @(m.c.en, m.c.drv) dqb <= #(DI) m.c.en ? m.c.drv : 16'hzzzz;
	assign dq = dqb;

	// the SVP's program fetch (SVP.vhd's MAS_IDLE and MAS_PROM_RD): the address stream is one per side, the same on both
	reg svp_on = 0, ce = 0, active = 0, busy = 0;
	reg [15:0] lfsr = 16'hACE1;
	integer fetches = 0, svbad = 0, wmax = 0, w = 0, wsum = 0;
	always @(posedge clk_sys) if (!svp_on) ce <= ~ce; else begin
		ce <= ~ce;
		if (busy) begin
			w = w + 1;
			if (r2 == k2) begin
				busy <= 0; active <= 0; fetches = fetches + 1; wsum = wsum + w; if (w > wmax) wmax = w;
				if (q2 !== w0(a2)) begin svbad = svbad + 1; if (svbad < 4) $display("%s fetch %h: %h", g ? "FAIL" : "BENCH reference", a2, q2); end
			end
		end else begin
			if (ce) active <= 1;
			if (active) begin
				lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
				a2 <= addr({1'b1, lfsr[14:0]}); r2 <= ~k2; busy <= 1; w = 0;   // the upper half is never written
			end
		end
	end
end endgenerate

// ---- port 1 and port 0, the same requests to both on the same clock; the acks and the data compared
reg [15:0] sh [0:32767];
integer i, t0, l0, l1, n0 = 0, gap, wr, x, dmax = 0, lmax = 0, lmax0 = 0, hist [0:15], bad = 0, refbad = 0, later = 0;
integer cyc = 0;
always @(posedge clk) cyc = cyc + 1;
initial for (i = 0; i < 16; i = i + 1) hist[i] = 0;
reg [15:0] g0, g1;
task access1(input integer ad, input integer wm, input [15:0] d); begin
	@(posedge clk); #100;
	a1 = addr(ad); d1 = d; {wh1, wl1} = wm; s[0].r1 = ~s[0].r1; s[1].r1 = ~s[1].r1; t0 = cyc; l0 = -1; l1 = -1;
	while (l0 < 0 || l1 < 0) begin
		@(posedge clk); #100;
		if (l0 < 0 && s[0].k1 == s[0].r1) begin l0 = cyc - t0; g0 = s[0].q1; end
		if (l1 < 0 && s[1].k1 == s[1].r1) begin l1 = cyc - t0; g1 = s[1].q1; end
		if (cyc - t0 > 200) begin $display("FAIL port 1 request never acknowledged (%0d %0d)", l0, l1); $finish; end
	end
	if (wm == 0 && g1 !== sh[ad]) begin bad = bad + 1; if (bad < 8) $display("FAIL read %h: %h, want %h", ad, g1, sh[ad]); end
	if (wm == 0 && g0 !== sh[ad]) begin refbad = refbad + 1; if (refbad < 8) $display("BENCH reference read %h: %h, want %h", ad, g0, sh[ad]); end
	if (wm & 1) sh[ad][7:0] = d[7:0];
	if (wm & 2) sh[ad][15:8] = d[15:8];
	if (l1 > lmax) lmax = l1;
	if (l0 > lmax0) lmax0 = l0;
	x = l1 - l0; if (x > 0) later = later + 1;
	if (x > 7) x = 7; if (x < -8) x = -8;
	hist[x + 8] = hist[x + 8] + 1;
end endtask

integer f0, f1, c0;
initial begin
	s[0].m.c.gapcheck = 0;
	for (i = 0; i < 65536; i = i + 1) begin
		if (i < 32768) sh[i] = w0(addr(i));
		s[0].m.c.mem[s[0].m.c.fold(addr(i)>>22, addr(i)>>0 & 13'h1fff, addr(i)>>13 & 9'h1ff)] = w0(addr(i));
		s[1].m.c.mem[s[1].m.c.fold(addr(i)>>22, addr(i)>>0 & 13'h1fff, addr(i)>>13 & 9'h1ff)] = w0(addr(i));
	end
	#(20*T) init = 0;
	// a download that starts before the init has ended, then at full speed: a word when the last is acknowledged
	for (i = 0; i < NDL; i = i + 1) begin
		@(posedge clk_sys); #100;
		a0 = addr(i); d0 = $random(seed); sh[i] = d0;
		s[0].r0 = ~s[0].r0; s[1].r0 = ~s[1].r0;
		while (s[0].k0 != s[0].r0 || s[1].k0 != s[1].r0) begin @(posedge clk_sys); #100; end
	end
	for (i = 0; i < NDL; i = i + 1) begin access1(i, 0, 0); repeat (20) @(posedge clk); end
	for (i = 0; i < 16; i = i + 1) hist[i] = 0; lmax = 0; lmax0 = 0; later = 0;
	s[0].svp_on = SVP; s[1].svp_on = SVP;
	@(posedge clk); f0 = s[0].fetches; f1 = s[1].fetches; c0 = cyc;
	for (i = 0; i < N; i = i + 1) begin
		wr = $random(seed);
		access1(wr[14:0], (wr[19:17] == 0) ? (wr[21:20] ? wr[21:20] : 3) : 0, $random(seed));
		gap = MING - (cyc - t0) + ((wr[24:22] == 0) ? wr[31:25] * 12 : wr[27:25]);
		if (gap > 0) repeat (gap) @(posedge clk);
	end
	$display("port 1: %0d accesses, latest ack %0d clocks (upstream %0d); later than upstream %0d; by clocks:", N, lmax, lmax0, later);
	for (i = 0; i < 16; i = i + 1) if (hist[i]) $display("   %0d: %0d", i - 8, hist[i]);
	f0 = s[0].fetches - f0; f1 = s[1].fetches - f1;
	if (SVP) $display("SSP fetches in %0d clocks: upstream %0d, here %0d (%0d ppm); longest wait %0d and %0d clk_sys", cyc - c0, f0, f1,
		(f1 - f0) * 1000000 / f0, s[0].wmax, s[1].wmax);
	// parks: the traffic goes on, waits, and is served after; the chip sees no command while parked
	for (i = 0; i < PARKS; i = i + 1) begin
		repeat ($unsigned($random(seed)) % 40) @(posedge clk);
		quiesce = 1; t0 = cyc;
		while (!parked) begin @(posedge clk); #100; if (cyc - t0 > 100) begin $display("FAIL never parked"); $finish; end end
		s[1].m.c.gapcheck = 0;
		repeat (2) @(posedge clk);          // the pads are one clock behind
		x = s[1].m.c.cmds;
		repeat (300 + 200 * i) @(posedge clk);
		if (x != s[1].m.c.cmds) begin $display("FAIL command while parked"); fails = fails + 1; end
		if (!parked) begin $display("FAIL left the park"); fails = fails + 1; end
		quiesce = 0; x = s[1].m.c.refreshes; s[1].m.c.nref = 0; s[1].m.c.gapcheck = 1;
		repeat (90) @(posedge clk);
		if (s[1].m.c.refreshes - x < 8) begin fails = fails + 1; if (fails < 4) $display("FAIL %0d refreshes made up after a park, 8 expected", s[1].m.c.refreshes - x); end
		for (gap = 0; gap < 50; gap = gap + 1) begin wr = $random(seed); access1(wr[14:0], 0, 0); repeat (30) @(posedge clk); end
	end
	if (refbad || s[0].svbad || s[0].m.c.errors) begin $display("BENCH the reference failed: %0d reads, %0d fetches, %0d chip errors", refbad, s[0].svbad, s[0].m.c.errors); $finish; end
	if (bad || fails || s[1].svbad || s[1].m.c.errors) $display("FAIL %0d wrong reads, %0d bench, %0d wrong fetches, %0d chip errors", bad, fails, s[1].svbad, s[1].m.c.errors);
	else if (lmax > 16) $display("FAIL port 1 waited %0d clocks: 16 is the longest the VDP's DMA was shown not to notice", lmax);
	else if (SVP && f1 < f0) $display("FAIL the SSP fetches slower than on the DE10");
	else $display("PASS %0d refreshes, %0d reads, %0d writes at the chip", s[1].m.c.refreshes, s[1].m.c.reads, s[1].m.c.writes);
	$finish;
end
endmodule
