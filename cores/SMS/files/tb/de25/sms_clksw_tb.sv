// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/pll.sv's PAL/NTSC switch with sms_ce, the SDRAM controller and a strict chip, under reads and writes: no short
// clock pulse, no lost enable, no wrong byte, no chip rule broken, `locked` steady, the rate that was asked for.
`timescale 1ps/1ps
module sms_clksw_tb;
parameter integer SWITCHES = 12, SEED = 1, VID = 1234, SLOT10 = 0, DS0 = 0, DS1 = 0, DO = 3000, DC = 3300, DI = 1500;
reg clk50 = 0; initial begin #777777; forever #10000 clk50 = ~clk50; end   // no edge before the release
reg up_lock = 0, rst_ntsc = 1, pal = 0;
initial begin #500000 rst_ntsc = 0; #900000 up_lock = 1; end
wire clk, sdclk0, hold, hold_s, parked, locked;
pll dut_pll(.refclk_pal(1'b0), .permit_cal(up_lock), .refclk_ntsc(1'b0), .rst_ntsc(rst_ntsc), .clk_fab(clk50), .pal(pal),
	.hold(hold), .parked(parked), .outclk_0(clk), .outclk_1(sdclk0), .locked(locked));
defparam dut_pll.pll_vid.START = VID;
defparam dut_pll.mux_sys.DSEL = DS0;
defparam dut_pll.mux_sdr.DSEL = DS1;
wire ce_cpu, ce_vdp, ce_pix, ce_sp;
sms_ce ce(.clk_sys(clk), .hold(hold), .hold_s(hold_s), .ce_cpu(ce_cpu), .ce_vdp(ce_vdp), .ce_pix(ce_pix), .ce_sp(ce_sp));
wire clkref = SLOT10 ? ce_pix : ce_cpu;
reg sdclk = 0; always @(sdclk0) sdclk <= #(DC) sdclk0;

reg rd = 0, we = 0; reg [24:0] raddr = 0, waddr = 0; reg [7:0] din = 0;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE; wire [7:0] dout; wire rdy, ack;
sdram ram(.SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE),
	.SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .init(~locked), .clk(clk), .clkref(clkref), .raddr(raddr), .rd(rd),
	.rd_rdy(rdy), .dout(dout), .waddr(waddr), .din(din), .we(we), .we_ack(ack), .pause(hold_s), .parked(parked));
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(ram.dq_oe, ram.dq_o) begin oe_p <= #(DO) ram.dq_oe; o_p <= #(DO) ram.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
sms_sdram_model chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;

integer bad = 0, runt = 0, lost = 0, lockdrop = 0, rate = 0, sw = 0, seed = SEED, reads = 0, pauses = 0;
// runts: both levels of both clocks at least 9 ns (half a period is 9.3)
time e0 = 0, e1 = 0;
always @(clk)    begin if (e0 > 0 && $time - e0 < 9000) runt = runt + 1; e0 = $time; end
always @(sdclk0) begin if (e1 > 0 && $time - e1 < 9000) runt = runt + 1; e1 = $time; end
// upstream's enables, stepped only on the falling edges that sms_ce counts: the sequence must be upstream's
reg [4:0] n = 0; reg [3:0] want = 0, zero = 0;
always @(negedge clk) begin : chk
	reg h; h = hold_s;
	if (!h) begin
		want = {n[0], (n % 5) == 4, (n % 10) == 9, n == 24 || n == 9};
		n = (n == 29) ? 5'd0 : n + 5'd1;
	end else begin want = 0; pauses = pauses + 1; end
	#1 if ({ce_sp, ce_vdp, ce_pix, ce_cpu} !== want) lost = lost + 1;
end
reg seen = 0;
always @(posedge clk50) begin if (locked) seen = 1; if (seen && !locked) lockdrop = lockdrop + 1; end

reg [7:0] gold [0:255]; reg stop = 0, written = 0;
function [24:0] place(input integer i); place = {i[1:0], i[2], 3'd0, i[7:3], 5'd0, i[7:0] * 8'd37, i[0]}; endfunction
integer i, k;
initial begin : cpu
	wait (locked);
	for (i = 0; i < 256; i = i + 1) begin
		gold[i] = $random(seed);
		@(posedge clk); waddr <= place(i); din <= gold[i]; we <= ~we; @(posedge clk); #1;
		while (we != ack) begin @(posedge clk); #1; end
	end
	written = 1;
	while (!stop) begin
		k = $unsigned($random(seed)) % 256;
		if ($unsigned($random(seed)) % 4 == 0) begin
			gold[k] = $random(seed);
			@(posedge clk); waddr <= place(k); din <= gold[k]; we <= ~we; @(posedge clk); #1;
			while (we != ack) begin @(posedge clk); #1; end
		end else begin
			do @(posedge clk); while (!clkref);
			raddr <= place(k); rd <= 1;
			do @(posedge clk); while (!clkref);
			reads = reads + 1;
			if (dout !== gold[k]) begin bad = bad + 1; if (bad < 4) $display("READ %h, wanted %h at %0t", dout, gold[k], $time); end
			do @(posedge clk); while (!clkref);
			rd <= 0;
			do @(posedge clk); while (!clkref);
		end
	end
end
time t0;
initial begin
	#1400000000;
	if (!written) begin $display("FAIL the first writes did not finish"); $finish; end
	for (sw = 0; sw < SWITCHES; sw = sw + 1) begin
		pal = ~pal;
		#($unsigned($random(seed)) % 60000000 + 15000000);
		@(posedge clk) t0 = $time; repeat (100) @(posedge clk);
		if ($time - t0 !== (pal ? 1879600 : 1862400)) rate = rate + 1;
		if (hold) rate = rate + 1;
	end
	stop = 1; #2000000;
	if (bad == 0 && runt == 0 && lost == 0 && lockdrop == 0 && rate == 0 && chip.errors == 0 && reads > 200)
		$display("PASS VID %0d SLOT10 %0d DS %0d/%0d: %0d switches, %0d reads, %0d paused clocks, longest refresh gap %0d ns", VID, SLOT10, DS0, DS1, SWITCHES, reads, pauses, chip.worst / 1000);
	else $display("FAIL VID %0d SLOT10 %0d: bad %0d runt %0d enables %0d lock %0d rate %0d chip %0d reads %0d pauses %0d", VID, SLOT10, bad, runt, lost, lockdrop, rate, chip.errors, reads, pauses);
	$finish;
end
initial begin #4000000000 $display("FAIL timeout"); $finish; end
endmodule
