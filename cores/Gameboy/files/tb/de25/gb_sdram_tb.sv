// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/gb_sdram.sh: rtl/sdram.sv (MISTER_DE25) on the strict chip model with random traffic: ch0 (CPU: bytes, or words
// as downloads and savestates), ch1 (save file: words) with the gate de25/rtl/gb_a5_save_gate.sv, ch2 idle. PAUSE=1: the
// machine is stopped, `refresh` runs as speedcontrol.vhd makes it and Gameboy.sv registers it (REFREG=0: without that
// register), and ch0 is used as gb_savestates.vhd does, by its busy flag. XRET (the way back to the FPGA) plus tOH is the least that the NES port's clean phases on the board
// allow. Every answer is compared with a shadow memory; the model's violation counts must be zero.
`timescale 1ps/1ps
module gb_sdram_tb;
parameter N = 30000, PH = 11000, SEED = 1, TAC = 8000, XRET = 3400, PERIOD = 16, WP = 8, PAUSE = 0, REFREG = 1;
localparam T = 14902;
reg clk = 0, clk_ph = 0, clk_sys = 0, init = 1;
initial forever begin clk = 1; clk_sys = ~clk_sys; #(T/2); clk = 0; #(T/2); end
initial begin #PH; forever begin clk_ph = 1; #(T/2); clk_ph = 0; #(T/2); end end

wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nCS, nRAS, nCAS, nWE, DQML, DQMH, SCLK, CKE;
reg [24:0] a0 = 0, a1 = 0; reg rd0 = 0, wr0 = 0, w0 = 0, rd1 = 0, wr1 = 0;
reg [15:0] d0 = 0, d1 = 0; wire [15:0] q0, q1; wire b0, b1, ok1;
gb_a5_save_gate gate(.clk(clk_sys), .cpu_rd(rd0), .save_ok(ok1));
// speedcontrol.vhd, PAUSED: on the falling edge, 10 of every 128 clocks
integer rcnt = 0; reg ref_n = 0, ref_p = 0;
always @(negedge clk_sys) if (PAUSE) begin ref_n <= rcnt > 117; rcnt <= rcnt == 0 ? 127 : rcnt - 1; end
always @(posedge clk_sys) ref_p <= ref_n;
wire refresh = REFREG ? ref_p : ref_n;
sdram dut(.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE),
	.SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(SCLK), .SDRAM_CKE(CKE), .init(init), .clk(clk), .clk_ph(clk_ph), .ch1_ok(ok1),
	.ch0_addr(a0), .ch0_rd(rd0), .ch0_wr(wr0), .ch0_word(w0), .ch0_din(d0), .ch0_dout(q0), .ch0_busy(b0),
	.ch1_addr(a1), .ch1_rd(rd1), .ch1_wr(wr1), .ch1_word(1'b1), .ch1_din(d1), .ch1_dout(q1), .ch1_busy(b1),
	.ch2_addr(25'd0), .ch2_rd(1'b0), .ch2_wr(1'b0), .ch2_din(8'd0), .ch2_dout(), .ch2_busy(), .refresh(refresh));
gb_sdram_model #(.TCK(T), .TAC(TAC), .XRET(XRET), .SEED(SEED)) chip(.clk(SCLK), .a(A), .ba(BA), .ncs(nCS), .nras(nRAS), .ncas(nCAS),
	.nwe(nWE), .dqml(DQML), .dqmh(DQMH), .dq(DQ));

// addresses from a small set, so rows, banks and last-word hits repeat; ch1 has its own part of bank 1 (as the save file
// has while the CPU is not writing it)
integer cnt = 0; always @(posedge clk_sys) cnt = cnt + 1;
integer rs = SEED, k, w, errs = 0, n0 = 0, nw0 = 0, n1 = 0, nw1 = 0;
reg [15:0] sh [0:4095]; reg sv [0:4095];     // shadow: {who, bank, row[2:0], column[5:0]} of 16-bit words
function [24:0] mkaddr(input who, input [10:0] x);
	mkaddr = {1'b0, who ? 1'b1 : x[10], 1'b0, 2'd0, x[8:6], 2'd0, who, x[9], 6'd0, x[5:0], 1'b0};
endfunction
reg [10:0] x0 = 0, x1 = 0; reg by = 0, stop = 0; reg [15:0] want;
task fail(input [8*16-1:0] what, input [15:0] got, input [15:0] exp);
	begin errs = errs + 1; if (errs < 8) $display("%0t %0s: %h, wanted %h", $time, what, got, exp); end
endtask
// Gameboy_DE25.sdc gives the read data two clk to clk_sys: they must change on its rising edge and at no other time
time t_sys = 0; always @(posedge clk_sys) t_sys = $time;
always @(q0 or q1) if ($time > 262000000 && $time != t_sys) fail("dout off clk_sys", q0, q1);
reg [15:0] m; reg j0;
time t_first_pre = 0;
initial begin
	for (k = 0; k < 4096; k = k + 1) sv[k] = 0;
	#1000000 init = 0;
	#260000000;
	if (PAUSE) for (k = 0; k < N; k = k + 1) begin
		x0 = $random(rs); w0 <= 1; d0 <= $random(rs); a0 <= mkaddr(0, x0); #1;
		want = sv[x0] ? sh[x0] : chip.peek(dut_bank(a0), dut_row(a0), dut_col(a0));
		j0 = 0;
		if (($random(rs) & 3) == 0) begin wr0 <= 1; sh[x0] = d0; sv[x0] = 1; nw0 = nw0 + 1; end
		else begin rd0 <= 1; n0 = n0 + 1; j0 = 1; end
		#1; while (!b0) @(posedge clk_sys) #1;
		rd0 <= 0; wr0 <= 0;
		@(posedge clk_sys) #1;
		while (b0) @(posedge clk_sys) #1;
		if (j0 && q0 !== want) fail("ch0 read", q0, want);
		if ((k & 3) == 3) repeat (8 + ($random(rs) & 31)) @(posedge clk_sys); // the DDR write after four words
		#1;
	end
	else for (k = 0; k < N; k = k + 1) begin
		// one CPU cycle: a read from clock 1 on, and in a write cycle a write from clock WP on, as rtl/gb.v makes them
		while (cnt % PERIOD != 0) @(posedge clk_sys) #1;
		if ($random(rs) & 1) x0 = $random(rs);          // else the same word again: a refresh in its place
		by = $random(rs); w0 <= ($random(rs) & 7) == 0; #1;
		a0 <= mkaddr(0, x0) | (w0 ? 0 : by); rd0 <= 1; #1;
		want = sv[x0] ? sh[x0] : chip.peek(dut_bank(a0), dut_row(a0), dut_col(a0)); n0 = n0 + 1;
		repeat (5) @(posedge clk_sys); #1;          // the answer is due ten clk after the request, whatever ch1 does
		if (w0 ? q0 !== want : q0[7:0] !== (by ? want[15:8] : want[7:0])) fail("ch0 read", q0, want);
		if (($random(rs) & 3) == 0) begin
			while (cnt % PERIOD != WP) @(posedge clk_sys) #1;
			d0 <= $random(rs); wr0 <= 1; #1;
			m = sv[x0] ? sh[x0] : chip.peek(dut_bank(a0), dut_row(a0), dut_col(a0));
			sh[x0] = w0 ? d0 : by ? {d0[7:0], m[7:0]} : {m[15:8], d0[7:0]}; sv[x0] = 1; nw0 = nw0 + 1;
		end
		while (cnt % PERIOD != PERIOD - 4) @(posedge clk_sys) #1;
		rd0 <= 0; wr0 <= 0;
		@(posedge clk_sys) #1;
	end
	stop = 1;
	repeat (80) @(posedge clk_sys);
	for (k = 0; k < 4096; k = k + 1) if (sv[k]) begin
		a0 = mkaddr(k[11], k[10:0]); m = chip.peek(dut_bank(a0), dut_row(a0), dut_col(a0));
		if (m !== sh[k]) fail("memory", m, sh[k]);
	end
	chip.report("gb");
	$display("ch0 %0d reads %0d writes; ch1 %0d reads %0d writes; %0d wrong; refreshes %0d in %0d us, first PRECHARGE at %0d us, SDRAM_CLK at %0d ps", n0, nw0, n1, nw1,
		errs, chip.n_ref, $time / 1000000, t_first_pre / 1000000, PH);
	if (errs == 0 && n1 > N/8 && nw1 > N/20 && chip.v_trcd + chip.v_trp + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_setup + chip.v_hold + chip.v_noact
		+ chip.v_actopen + chip.v_refopen + chip.v_dqclash + chip.v_trp_ref + chip.v_tras == 0 && chip.n_mode == 1 && chip.cl == 2 && chip.n_ref_pre_mrs >= 8
		&& t_first_pre >= 200000000 && chip.n_ref * 7812500.0 > ($time - 262000000)) $display("PASS"); else $display("FAIL");
	$finish;
end
always @(posedge SCLK) if (chip.n_pre > 0 && t_first_pre == 0) t_first_pre = $time;
function [1:0]  dut_bank(input [24:0] a); dut_bank = a[24:23]; endfunction
function [12:0] dut_row(input [24:0] a);  dut_row = a[13:1]; endfunction
function [9:0]  dut_col(input [24:0] a);  dut_col = {1'b0, a[22:14]}; endfunction

// ch1: back to back, as the save path does it (held until busy rises)
reg [15:0] want1; reg busy_q = 0; integer j;
initial begin
	#262000000;
	while (!stop) begin
		repeat ($random(rs) & 7) @(posedge clk_sys);
		x1 = $random(rs) & 1023; #1;
		a1 <= mkaddr(1, x1); d1 <= $random(rs);
		if ($random(rs) & 1) begin wr1 <= 1; #1; sh[{1'b1, x1}] = d1; sv[{1'b1, x1}] = 1; nw1 = nw1 + 1; end
		else begin rd1 <= 1; #1; want1 = sv[{1'b1, x1}] ? sh[{1'b1, x1}] : chip.peek(dut_bank(a1), dut_row(a1), dut_col(a1)); n1 = n1 + 1; end
		j = 0;
		while (!b1 && j < 200) begin @(posedge clk_sys); j = j + 1; #1; end
		if (j >= 200) begin fail("ch1 stuck", 0, 0); $finish; end
		rd1 <= 0; wr1 <= 0;
		w = rd1;
		while (b1) begin @(posedge clk_sys); #1; end
		if (w && q1 !== want1) fail("ch1 read", q1, want1);
	end
end
endmodule
