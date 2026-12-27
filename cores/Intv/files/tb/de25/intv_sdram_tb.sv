// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/intv/sdram.sv's DE25 text on a strict chip at pin level (tb/de25/intv_sdram.sh), beside upstream's text on an
// ideal one: every word right, a read as many clocks long as upstream's, and a refresh often enough, idle or busy.
`timescale 1ps/1ps
// upstream's SDRAM_CLK register
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "",
	lpm_type = "", oe_reg = "", power_up_high = "", width = 1)
(input datain_h, input datain_l, input outclock, output dataout, input aclr, input aset, input oe, input outclocken,
	input sclr, input sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule

module intv_sdram_tb;
parameter integer T = 23280, P = 18600;              // clk's period; the SDRAM clock's phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk's; pin to register
parameter integer N = 4000, SEED = 1, T_AC = 8000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0, idclk = 0;
always @(clk) begin sdclk <= #(P + DC) clk; idclk <= #(T - 2000) clk; end

reg         init = 1, rd = 0, wr = 0;
reg  [24:0] addr = 0;
reg  [15:0] din = 0;
reg   [1:0] wtbt = 0;

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, ready; wire [15:0] dout;
sdram dut(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .SDRAM_CLK(), .wtbt(wtbt),
	.addr(addr), .dout(dout), .din(din), .wr(wr), .rd(rd), .ready(ready));
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML};
	{nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.SDRAM_QE, dut.SDRAM_Q) begin oe_p <= #(DO) dut.SDRAM_QE; o_p <= #(DO) dut.SDRAM_Q; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
intv_sdram_model #(.T_AC(T_AC)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p),
	.ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// upstream's text, renamed by the script, its chip at a clock phase with no delays that suits this sheet's hold time;
// its refresh interval is the DE10's, so that chip does not watch the gap
wire [15:0] dq0; wire [12:0] A0; wire [1:0] BA0; wire DQML0, DQMH0, nCS0, nWE0, nRAS0, nCAS0, ready0; wire [15:0] dout0;
sdram_de10 ref0(.init(init), .clk(clk), .SDRAM_DQ(dq0), .SDRAM_A(A0), .SDRAM_DQML(DQML0), .SDRAM_DQMH(DQMH0), .SDRAM_BA(BA0),
	.SDRAM_nCS(nCS0), .SDRAM_nWE(nWE0), .SDRAM_nRAS(nRAS0), .SDRAM_nCAS(nCAS0), .SDRAM_CKE(), .SDRAM_CLK(), .wtbt(wtbt),
	.addr(addr), .dout(dout0), .din(din), .wr(wr), .rd(rd), .ready(ready0));
intv_sdram_model #(.T_AC(5000), .REF_GAP(2000000000)) chip0(.clk(idclk), .cs_n(nCS0), .ras_n(nRAS0), .cas_n(nCAS0),
	.we_n(nWE0), .ba(BA0), .a(A0), .dqm({DQMH0, DQML0}), .dq(dq0));

// 1024 places over every bank and both ends of the column range; the model folds rows above 1023
function [24:0] place(input integer i); place = {i[1:0], i[9:2], i[0], 3'b000, i[4:0] ^ i[9:5], i[4:0], 1'b0}; endfunction
reg [15:0] gold [0:1023];
integer i, j, k, m, bad = 0, seed = SEED, r0;
integer n1, n0, min1 = 1000, max1 = 0, min0 = 1000, max0 = 0;

// a request as cart.vhd makes it: one clock of rd or wr, ready looked at from the second clock on
task go(input w, input [24:0] ad, input [15:0] v, input [1:0] mask); begin
	@(posedge clk); addr <= ad; din <= v; wtbt <= mask; wr <= w; rd <= ~w;
	@(posedge clk); wr <= 0; rd <= 0; n1 = 0; n0 = 0; k = 0; #1;
	while (!(ready && ready0 && k > 0)) begin
		if (!(ready && k > 0)) n1 = n1 + 1;
		if (!(ready0 && k > 0)) n0 = n0 + 1;
		@(posedge clk); #1; k = k + 1;
		if (k > 100) begin $display("no ready"); bad = bad + 1; k = 0; disable go; end
	end
end endtask
task put(input integer a, input [15:0] v, input [1:0] mask); begin
	go(1, place(a), v, mask);
	if (mask[0]) gold[a][7:0] = v[7:0];
	if (mask[1]) gold[a][15:8] = v[15:8];
end endtask
task get(input integer a, input cached); begin
	go(0, place(a), 16'h0, 2'b11);
	if (dout !== gold[a] || dout0 !== gold[a]) begin
		bad = bad + 1;
		if (bad < 5) $display("READ %h: %h, upstream %h, wanted %h at %0t", place(a), dout, dout0, gold[a], $time);
	end
	if (!cached) begin
		if (n1 < min1) min1 = n1; if (n1 > max1) max1 = n1;
		if (n0 < min0) min0 = n0; if (n0 > max0) max0 = n0;
	end
	// the word stays until the next request
	repeat (3) @(posedge clk); #1;
	if (dout !== gold[a]) begin bad = bad + 1; $display("the word did not stay"); end
end endtask

initial begin
	#(T * 20 + 3) init = 0;
	wait (ready === 1'b1 && ready0 === 1'b1);
	if (!chip.mode_set) begin bad = bad + 1; $display("ready before the mode register"); end
	for (i = 0; i < 1024; i = i + 1) put(i, $random(seed), 2'b11);
	r0 = -1;
	for (i = 0; i < N; i = i + 1) begin
		m = $unsigned($random(seed)) % 1024;
		j = $unsigned($random(seed)) % 8;
		case (j)
			0: put(m, $random(seed), 2'b11);
			1: put(m, $random(seed), 2'b01);
			2: put(m, $random(seed), 2'b10);
			default: get(m, m == r0);
		endcase
		r0 = j < 3 ? -1 : m;      // a second read of the same word is answered without the chip, on both boards
		repeat ($unsigned($random(seed)) % 40) @(posedge clk);
	end
	// no request for 2 ms: 8192 rows in 64 ms need 256 refreshes
	m = chip.refreshes; #2000000000;
	if (chip.refreshes - m < 256) begin bad = bad + 1; $display("%0d refreshes in 2 ms", chip.refreshes - m); end
	// the 2 MB clear's pace, 3 clocks between writes, for 1 ms
	m = chip.refreshes; k = 0;
	for (i = 0; i < 5000; i = i + 1) begin put(i % 1024, i * 37, 2'b11); repeat (3) @(posedge clk); end
	$display("busy: %0d refreshes over 5000 writes, longest gap %0d ns", chip.refreshes - m, chip.worst / 1000);
	for (i = 0; i < 1024; i = i + 1) get(i, 1);
	if (min1 != min0) begin bad = bad + 1; $display("shortest read %0d clocks, upstream's %0d", min1, min0); end
	if (max1 > min1 + 9) begin bad = bad + 1; $display("longest read %0d clocks", max1); end
	if (bad == 0 && chip.errors == 0 && chip0.errors == 0 && clash == 0 && chip.reads > N / 4)
		$display("PASS T %0d P %0d DO %0d DC %0d DI %0d: %0d reads, %0d to %0d clocks (upstream %0d to %0d)", T, P, DO, DC, DI,
			chip.reads, min1, max1, min0, max0);
	else $display("FAIL T %0d P %0d DO %0d DC %0d DI %0d: %0d wrong, chip %0d, ideal chip %0d, clash %0d", T, P, DO, DC, DI,
		bad, chip.errors, chip0.errors, clash);
	$finish;
end
endmodule
