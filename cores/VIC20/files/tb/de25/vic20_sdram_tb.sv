// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv's DE25 text on a strict chip at pin level (tb/de25/vic20_sdram.sh), in lockstep with the DE10 text on an
// ideal chip while the VIC's phase stands still; then slots cut by the VIC's reset, a Megacart download with random
// gaps through VIC20.sv's byte window (copied here: mc_cnt), and a stop for a change of clocks.
`timescale 1ps/1ps
module vic20_sdram_tb;
parameter integer T = 28194, P = 10000;              // clk's period; the SDRAM clock's phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk's; pin to register
parameter integer N = 6000, NCUT = 4000, NDL = 6000, SEED = 1, T_AC = 8000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0, idclk = 0;
always @(clk) begin sdclk <= #(P + DC) clk; idclk <= #(T - 1200) clk; end

// ---- the machine: p2 is up for 16 clocks in 32; the CPU's address, data and direction change after it falls
reg   [4:0] cnt = 0;
reg         cut = 0, sel = 0, rw = 1;
wire        p2 = cnt[4];
always @(posedge clk) cnt <= cut ? 5'd0 : cnt + 5'd1;
reg  [24:0] caddr = 0;
reg   [7:0] cdata = 0;

// ---- VIC20.sv's window for a downloaded byte
reg         dl = 0, iwr = 0;
reg  [24:0] iaddr = 0;
reg   [7:0] idata = 0;
reg   [4:0] mc_cnt = 0;
wire        mc_wait = (mc_cnt != 0);
always @(posedge clk) if (iwr) mc_cnt <= 5'd16; else if (mc_wait) mc_cnt <= mc_cnt - 5'd1;
wire        mc_dl = dl | mc_wait;

reg         init = 1, quiesce = 0;
wire        clkref = mc_dl ? 1'b0 : p2;
wire  [7:0] din  = mc_dl ? idata : cdata;
wire [24:0] addr = mc_dl ? iaddr : caddr;
wire        we   = mc_dl ? (mc_cnt > 8) : (sel & p2 & ~rw);
wire        oe   = mc_dl ? 1'b0 : (sel & p2 & rw);

// ---- the DE25 text, its pins delayed to and from the strict chip
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, ready, parked; wire [7:0] dout;
sdram dut(.SDRAM_CLK(), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS),
	.SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .init(init), .clk(clk), .clkref(clkref), .din(din),
	.dout(dout), .addr(addr), .oe(oe), .we(we), .clk_sdram(clk), .quiesce(quiesce & ~mc_wait), .parked(parked), .ready(ready));
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML};
	{nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
vic20_sdram_model #(.T_AC(T_AC)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p),
	.ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0, notnop = 0;
always @(posedge sdclk) begin
	if (oe_p && chip.en) clash = clash + 1;
	if (parked && {nRAS_p, nCAS_p, nWE_p} != 3'b111) notnop = notnop + 1;
end

// ---- upstream's text (renamed by the script). It takes the word 3 clocks after READ, behind this sheet's hold time for
// the DE10's clock, so its chip has no delays and a late clock; its start-up is not this chip's either
wire [15:0] dq0; wire [12:0] A0; wire [1:0] BA0; wire DQML0, DQMH0, nCS0, nWE0, nRAS0, nCAS0; wire [7:0] dout0;
sdram_de10 ref0(.SDRAM_CLK(), .SDRAM_DQ(dq0), .SDRAM_A(A0), .SDRAM_DQML(DQML0), .SDRAM_DQMH(DQMH0), .SDRAM_BA(BA0), .SDRAM_nCS(nCS0),
	.SDRAM_nWE(nWE0), .SDRAM_nRAS(nRAS0), .SDRAM_nCAS(nCAS0), .SDRAM_CKE(), .init(init), .clk(clk), .clkref(clkref), .din(din),
	.dout(dout0), .addr(addr), .oe(oe), .we(we));
vic20_sdram_model #(.T_AC(5000), .STRICT_INIT(0), .REF_GAP(2000000000)) chip0(.clk(idclk), .cs_n(nCS0), .ras_n(nRAS0),
	.cas_n(nCAS0), .we_n(nWE0), .ba(BA0), .a(A0), .dqm({DQMH0, DQML0}), .dq(dq0));

// 1024 places over every bank, both halves of the columns, many rows
function [24:0] place(input integer i); begin
	place = 0; place[24:23] = i[1:0]; place[22] = i[2]; place[18:12] = i[9:3]; place[11:9] = i[2:0] ^ i[5:3];
	place[8:1] = i * 37; place[0] = i[0] ^ i[4];
end endfunction
reg [7:0] gold [0:1023];
integer i, k, op, bad = 0, lock = 0, lockbad = 0, reads = 0, seed = SEED, e0 = 0, e1 = 0, r0;
reg     cmp = 0;
always @(negedge clk) if (cmp) begin
	lock = lock + 1;
	if (dout !== dout0 || {nRAS, nCAS, nWE, A, BA} !== {nRAS0, nCAS0, nWE0, A0, BA0}) begin
		lockbad = lockbad + 1;
		if (lockbad < 5) $display("LOCKSTEP at %0t: dout %h/%h, command %b/%b", $time, dout, dout0, {nRAS, nCAS, nWE}, {nRAS0, nCAS0, nWE0});
	end
end
task cycle0; begin repeat (3) @(posedge clk); #1; while (cnt != 31) begin @(posedge clk); #1; end @(posedge clk); #1; end endtask
// one machine cycle: OP 0 idle, 1 read, 2 write; AT is the clock of a reset of the VIC in it (32: none)
task cycle(input integer o, input integer n, input [7:0] v, input integer at); begin
	while (cnt != 2) begin @(posedge clk); #1; end
	sel = (o != 0); rw = (o != 2); caddr = place(n); cdata = v;
	while (cnt != 31 && cnt != at) begin @(posedge clk); #1; end
	// after its reset the CPU stays in its own for 4096 enables, so the controller has a cycle to join the new phase in
	if (at < 31) begin cut = 1; @(posedge clk); #1; cut = 0; sel = 0; cycle0; end
	else begin
		if (o == 1) begin
			reads = reads + 1;
			if (dout !== gold[n]) begin bad = bad + 1; if (bad < 5) $display("READ %h: %h, wanted %h at %0t", caddr, dout, gold[n], $time); end
		end
		if (o == 2) gold[n] = v;
		@(posedge clk); #1;
	end
end endtask

initial begin
	#(T * 20 + 3) init = 0;
	wait (ready === 1'b1); @(posedge clk); #1;
	if (!chip.mode_set) begin bad = bad + 1; $display("ready before the mode register"); end
	for (i = 0; i < 1024; i = i + 1) cycle(2, i, $random(seed), 32);
	cycle(1, 5, 0, 32);
	e0 = chip0.errors; cmp = 1;
	for (i = 0; i < N; i = i + 1) cycle($unsigned($random(seed)) % 3, $unsigned($random(seed)) % 1024, $random(seed), 32);
	cmp = 0; e1 = chip0.errors - e0; chip0.mute = 1;   // from here upstream's text breaks tRFC: its slots are cut
	// the VIC's reset at any clock: it cuts a request or a refresh short on the DE10. A write cut short is made again
	for (i = 0; i < NCUT; i = i + 1) begin
		op = $unsigned($random(seed)) % 3; k = $unsigned($random(seed)) % 1024;
		cycle(op, k, $random(seed), 3 + $unsigned($random(seed)) % 28);
		if (op == 2) cycle(2, k, $random(seed), 32);
		cycle(1, $unsigned($random(seed)) % 1024, 0, 32);
	end
	for (i = 0; i < 1024; i = i + 1) cycle(1, i, 0, 32);
	// a download while the machine runs, the next byte 1 to 20 clocks after the wait falls
	sel = 0; repeat (7) @(posedge clk); #1 dl = 1; r0 = chip.refreshes;
	for (i = 0; i < NDL; i = i + 1) begin
		repeat (1 + (i < 1000 ? 0 : $unsigned($random(seed)) % 20)) @(posedge clk); #1;
		iaddr = i; idata = i * 7 + (i >> 8); iwr = 1; @(posedge clk); #1 iwr = 0;
		if (i == NDL - 1) dl = 0;        // the end of the download comes with the last byte's wait still up
		while (mc_wait) begin @(posedge clk); #1; end
	end
	$display("download: %0d bytes, %0d refreshes, longest gap so far %0d ns", NDL, chip.refreshes - r0, chip.worst / 1000);
	cycle0; cycle0;
	for (i = 0; i < NDL; i = i + 1) begin
		while (cnt != 2) begin @(posedge clk); #1; end
		sel = 1; rw = 1; caddr = i;
		while (cnt != 31) begin @(posedge clk); #1; end
		if (dout !== ((i * 7 + (i >> 8)) & 255)) begin bad = bad + 1; if (bad < 9) $display("DOWNLOAD %h: %h", i, dout); end
		@(posedge clk); #1;
	end
	// a stop from the middle of an access; the start-up starts over only when the lock falls
	for (i = 0; i < 40; i = i + 1) begin
		cycle(2, i, i * 3, 32); cycle(1, i, 0, 32);
		sel = 1; rw = i[0]; caddr = place(2000); cdata = 0;
		repeat (i) @(posedge clk); #1 quiesce = 1; chip.gapcheck = 0;
		repeat (60) @(posedge clk); #1;
		if (!parked) begin bad = bad + 1; if (bad < 9) $display("did not park"); end
		repeat (200) @(posedge clk); #1 quiesce = 0; sel = 0;
		repeat (20) @(posedge clk); #1 chip.t_ref = $time; chip.gapcheck = 1;
		if (parked) begin bad = bad + 1; $display("parked without quiesce"); end
		cycle(1, i, 0, 32);
	end
	if (bad == 0 && lockbad == 0 && chip.errors == 0 && e1 == 0 && clash == 0 && notnop == 0 && lock > N * 30 && reads > N / 4)
		$display("PASS T %0d P %0d DO %0d DC %0d DI %0d: %0d reads, %0d clocks in lockstep; upstream's text outside them: %0d faults", T, P, DO, DC, DI, reads, lock, chip0.errors - e0);
	else $display("FAIL T %0d P %0d DO %0d DC %0d DI %0d: %0d wrong, lockstep %0d, chip %0d, ideal chip %0d, clash %0d, commands while parked %0d",
		T, P, DO, DC, DI, bad, lockbad, chip.errors, e1, clash, notnop);
	$finish;
end
endmodule
