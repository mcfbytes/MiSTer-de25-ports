// SPDX-License-Identifier: GPL-3.0-or-later
// The AES/MVS clock switch (de25/rtl/pll.sv) under live traffic: the SDRAM controller on two strict chips and the
// DDR client on its model, each kept through every switch, with the two PLLs at real periods and unrelated phases.
`timescale 1ps/1ps

module ng_pll #(parameter real HALF = 5172.1, parameter integer START = 0)
(input wire refclk, rst, permit_cal, output reg outclk_0, outclk_1, outclk_2, output reg locked);
initial begin
	outclk_0 = 0; outclk_1 = 0; locked = 0;
	#(START); locked <= #2000000 1;
	forever begin outclk_1 = ~outclk_1; outclk_0 = 1; #(HALF); outclk_0 = 0; #(HALF); end
end
initial begin outclk_2 = 0; #(START + 5000); forever begin outclk_2 = 1; #(HALF); outclk_2 = 0; #(HALF); end end
endmodule
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, outclk_1, outclk_2, locked);
ng_pll #(.HALF(5172.164)) p(refclk, rst, permit_cal, outclk_0, outclk_1, outclk_2, locked);
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, outclk_1, outclk_2, locked);
ng_pll #(.HALF(5208.333), .START(`VID_START)) p(refclk, rst, 1'b1, outclk_0, outclk_1, outclk_2, locked);
endmodule
// intelclkctrl's glitch-free select: each side leaves and enters on its own falling edge
module ng_clkmux(input wire inclk0x, inclk1x, clkselect, output wire outclk);
reg [1:0] e0 = 2'b11, e1 = 2'b00;
always @(negedge inclk0x) e0 <= {e0[0], ~clkselect & ~e1[1]};
always @(negedge inclk1x) e1 <= {e1[0],  clkselect & ~e0[1]};
assign outclk = (inclk0x & e0[1]) | (inclk1x & e1[1]);
endmodule

module tb;
integer SEED = 1, SWITCHES = 24;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg mvs = 0, init = 1;
wire c96, c48, csd, quiesce, locked, parked, dd_idle;
wire [7:0] status;
pll u(.refclk(clk50), .permit_cal(1'b1), .refclk_mvs(clk50), .rst_mvs(1'b0), .clk_fab(clk50), .rst(1'b0), .mvs(mvs),
	.parked(parked), .ddr_idle(dd_idle), .quiesce(quiesce), .outclk_0(c96), .outclk_1(c48), .outclk_2(csd), .locked(locked), .status(status));

integer errors = 0, n_rd = 0, n_wr = 0, n_dd = 0, sel_moves = 0, runts = 0, n_cp = 0;
task bad(input string w); errors = errors + 1; if (errors < 9) $display("FAIL %s at %0t", w, $time); endtask

// ---- SDRAM: single words, four-word reads and the copy port, kept busy ----
wire [12:0] SA; wire [1:0] SBA; wire nCS, nRAS, nCAS, nWE, QH, QL; tri [15:0] DQ;
reg [26:1] a = 0; reg [15:0] din = 0; reg wr = 0, rd = 0, one = 0, rf = 0, cpreq = 0; wire [15:0] dout; wire ready, cprd, cpbusy;
reg [15:0] cpd = 0;
sdram S(.init(init), .clk(c96), .clk_ram(csd), .SDRAM_DQ(DQ), .SDRAM_A(SA), .SDRAM_DQML(QL), .SDRAM_DQMH(QH), .SDRAM_BA(SBA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .SDRAM_CLK(), .addr(a), .dout(dout), .din(din),
	.wr(wr), .bs(2'b11), .rd(rd), .one(one), .ready(ready), .refresh(rf), .cpaddr(26'h3010000), .cpdin(cpd), .cprd(cprd), .cpreq(cpreq),
	.cpbusy(cpbusy), .quiesce(quiesce), .parked(parked));
wire [15:0] q0, q1; wire oe0, oe1;
neogeo_chip #(.CHIP(0)) C0(.clk(c96), .cs_n(nCS),  .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({QH, QL}), .d(DQ), .q(q0), .oe(oe0));
neogeo_chip #(.CHIP(1)) C1(.clk(c96), .cs_n(~nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({QH, QL}), .d(DQ), .q(q1), .oe(oe1));
assign DQ = oe0 ? q0 : oe1 ? q1 : 16'hzzzz;
always @(posedge c96) if (cprd) cpd <= cpd + 16'h1357;
reg [15:0] shadow [0:4095]; reg [4095:0] val = 0;
function [26:1] adr(input [11:0] i); adr = {i[11:7], 12'd0, i[6:0], 2'b00}; endfunction
integer i, k;
reg [11:0] w;
initial begin
	void'($value$plusargs("seed=%d", SEED)); k = $urandom(SEED);
	#5000000; @(posedge c96); init <= 0;
	while (~ready) @(posedge c96);
	forever begin
		w = $urandom; k = $urandom_range(0, 9);
		if (k == 0) rf <= ~rf;
		else if (k == 1 && n_cp < 400) begin cpreq <= 1; @(posedge c96); while (~cpbusy) @(posedge c96); cpreq <= 0; while (cpbusy) @(posedge c96); n_cp = n_cp + 1; end
		else if (k < 5 || ~val[w]) begin
			a <= adr(w); din <= $urandom; wr <= 1; @(posedge c96); while (ready) @(posedge c96); wr <= 0; shadow[w] = din; val[w] = 1; n_wr = n_wr + 1;
			while (~ready) @(posedge c96);
		end
		else begin
			a <= adr(w); one <= k[0]; rd <= 1; @(posedge c96); while (ready) @(posedge c96); rd <= 0; while (~ready) @(posedge c96);
			n_rd = n_rd + 1; if (dout !== shadow[w]) bad($sformatf("SDRAM word %h: %h, wrote %h", adr(w), dout, shadow[w]));
		end
		repeat ($urandom_range(0, 6)) @(posedge c96);
	end
end

// ---- DDR: ADPCM-A and -B bytes ----
wire [7:0] BC, BE; wire [28:0] DA; wire [63:0] DO, DI; wire BUSY, RDY, RD, WE;
reg [27:0] ra = 0, rb = 0; reg [2:0] rch = 0; reg rq = 0, rq2 = 0; wire ack, ack2; wire [7:0] d1, d2;
ddram D(.DDRAM_CLK(c96), .DDRAM_BUSY(BUSY), .DDRAM_BURSTCNT(BC), .DDRAM_ADDR(DA), .DDRAM_DOUT(DO), .DDRAM_DOUT_READY(RDY), .DDRAM_RD(RD),
	.DDRAM_DIN(DI), .DDRAM_BE(BE), .DDRAM_WE(WE), .cache_reset(1'b0), .wraddr(28'd0), .din(16'd0), .we_byte(1'b0), .we_req(1'b0), .we_ack(),
	.rdaddr(ra), .rdch(rch), .dout(d1), .rd_req(rq), .rd_ack(ack), .rdaddr2(rb), .dout2(d2), .rd_req2(rq2), .rd_ack2(ack2),
	.cpaddr(28'd0), .cpdout(), .cpwr(), .cpreq(1'b0), .cpbusy(), .quiesce(quiesce), .idle(dd_idle));
neogeo_ddr #(.MB(1)) M(.clk(c96), .latency(200), .hiccup(1'b1), .DDRAM_CLK(c96), .DDRAM_BUSY(BUSY), .DDRAM_BURSTCNT(BC), .DDRAM_ADDR(DA),
	.DDRAM_DOUT(DO), .DDRAM_DOUT_READY(RDY), .DDRAM_RD(RD), .DDRAM_DIN(DI), .DDRAM_BE(BE), .DDRAM_WE(WE));
function [7:0] by(input [19:0] x); by = x[7:0] ^ {x[14:8], x[19]} ^ {4'd0, x[18:15]}; endfunction
initial for (int m = 0; m < 131072; m++) for (int b = 0; b < 8; b++) M.mem[m][b*8 +: 8] = by(m * 8 + b);
initial begin
	#8000000;
	forever begin
		ra <= $urandom_range(0, 1048575); rch <= $urandom_range(0, 5); rq <= ~rq; if ($urandom_range(0, 3) == 0) begin rb <= $urandom_range(0, 1048575); rq2 <= ~rq2; end
		@(posedge c96); @(posedge c96); while (ack != rq || ack2 != rq2) @(posedge c96);
		@(posedge c96); n_dd = n_dd + 1; if (d1 !== by(ra[19:0])) bad($sformatf("DDR byte %h: %h", ra, d1)); if (d2 !== by(rb[19:0]) && rq2) bad("DDR byte, B");
		repeat ($urandom_range(0, 30)) @(posedge c96);
	end
end

// ---- checks ----
always @(u.sel) if ($time > 0) begin
	sel_moves = sel_moves + 1;
	if (!(quiesce && parked && dd_idle)) bad("the select moved without a park");
	if (|C0.open || |C1.open || D.state != 0 || M.h != M.tl) bad("the select moved with a bank open or DDR owed");
end
// a short phase is allowed nowhere: the select's own cells must keep every half period
time e96 = 0, e48 = 0, esd = 0;
always @(c96) begin if (e96 && $time > 6000000 && $time - e96 < 5100) begin runts = runts + 1; bad("a runt on 96 MHz"); end e96 = $time; end
always @(c48) begin if (e48 && $time > 6000000 && $time - e48 < 10200) begin runts = runts + 1; bad("a runt on 48 MHz"); end e48 = $time; end
always @(csd) begin if (esd && $time > 6000000 && $time - esd < 5100) begin runts = runts + 1; bad("a runt on the SDRAM clock"); end esd = $time; end
always @(posedge c96) if (parked && {nRAS, nCAS, nWE} != 3'b111) bad("a command while parked");
// 48 rises with 96 whenever a memory may run
time r96 = 0;
always @(posedge c96) r96 = $time;
always @(posedge c48) #1 if (!quiesce && $time > 6000000 && r96 != $time - 1) bad("48 MHz does not rise with 96 MHz");
integer q_worst = 0; time qs = 0;
always @(posedge quiesce) qs = $time;
always @(negedge quiesce) if ($time > 0 && ($time - qs) / 1000 > q_worst) q_worst = ($time - qs) / 1000;

initial begin
	wait (locked & ~init & ready);
	for (i = 0; i < SWITCHES; i = i + 1) begin
		#(64'd1000 * $urandom_range(100000, 400000));
		mvs <= ~mvs;
		if (i % 5 == 4) begin #(64'd1000 * $urandom_range(1, 9000)); mvs <= ~mvs; #(64'd1000 * $urandom_range(1, 9000)); mvs <= ~mvs; end    // changed again during a switch
		#30000000; if (u.sel != mvs || quiesce) bad("not on the clock asked for");
	end
	#200000000;
	errors = errors + C0.errs + C1.errs;
	$display("%0d switches (select moved %0d times), quiesce at most %0d ns; SDRAM %0d writes %0d reads %0d copies, rule breaks %0d; DDR %0d bytes; runts %0d",
		SWITCHES, sel_moves, q_worst, n_wr, n_rd, n_cp, C0.errs + C1.errs, n_dd, runts);
	$display("%s neogeo_clksw: %0d errors", (errors != 0 || sel_moves < SWITCHES || n_rd < 1000 || n_dd < 1000) ? "FAIL" : "PASS", errors);
	$finish;
end
initial begin #(64'd60_000_000_000); $display("FAIL neogeo_clksw: timeout, state %0d", u.st); $finish; end
endmodule
