// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dram/sdram.v under MISTER_DE25 on a strict chip at pin level. Port 1 as the arbiter drives it: a request taken every 12
// clocks at `cyc`, its write data one phase later, its read data sampled nine clocks after. Port 2 as gs_top.v: a request is held
// until ack. First a ROM goes in through port 1 and comes back through port 2, as General Sound's does.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module tsconf_sdram_tb;
parameter integer T = 11904, P = 6878;               // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer T_AC = 8000, SEED = 1, N = 20000;  // the chip's limit at CL2; slots of random traffic

reg clk = 0, pre = 0;      // `pre`: SDRAM clocks before clk's first edge: the chip sees the pins' power-up level
initial begin repeat (4) #(T/2) pre = ~pre; forever #(T/2) clk = ~clk; end
reg sdclk = 0; always @(clk, pre) sdclk <= #(P + DC) clk | pre;

integer seed = SEED, bad = 0, early = 0;
function automatic [31:0] rnd(input integer dummy); rnd = $unsigned($random(seed)) >> 7; endfunction   // the low bits of $random repeat
task automatic fail(input string s); begin bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time); end endtask

// ---- the controller
reg         init = 1, cyc = 0, cur_cpu = 0, r1 = 0, rnw1 = 1, p2 = 0, rnw2 = 1;
reg   [1:0] be1 = 3, be2 = 3;
reg  [23:0] a1 = 0, a2 = 0;
reg  [15:0] d1 = 0, d2 = 0;
wire [15:0] q1, q1c, q2;
wire        ack2, ready;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.clk(clk), .clk_ph(clk), .init(init), .ready(ready), .cyc(cyc), .port1_curr_cpu(cur_cpu), .port1_bsel(be1), .port1_a(a1),
	.port1_di(d1), .port1_do(q1), .port1_do_cpu(q1c), .port1_req(r1), .port1_rnw(rnw1), .port2_bsel(be2), .port2_a(a2),
	.port2_di(d2), .port2_do(q2), .port2_req(p2 & ~ack2), .port2_rnw(rnw2), .port2_ack(ack2), .SDRAM_DQ(dqf), .SDRAM_A(A),
	.SDRAM_BA(BA), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS),
	.SDRAM_nWE(nWE), .SDRAM_CKE(CKE), .SDRAM_CLK());

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
initial #1 begin   // the power-up level, which makes no event
	A_p = A; BA_p = BA; DQM_p = {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} = {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
tsconf_sdram_model #(.T_AC(T_AC), .REF_GAP(200000000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- what each word must be. 256 addresses in each port's bank: every address bit alone, and random ones
reg [15:0] shadow [0:(1<<24)-1];
reg [23:0] t1 [0:255], t2 [0:255];
integer i;
initial for (i = 0; i < 256; i = i + 1) begin
	t1[i] = {2'b00, i < 22 ? 22'd1 << i : i == 22 ? 22'd0 : i == 23 ? 22'h3fffff : rnd(0) & 22'h3fffff};
	t2[i] = {2'b01, t1[i][21:0]};
end
function [15:0] rom(input [23:0] a); rom = a[15:0] * 16'd40503 ^ {a[23:16], 8'ha3}; endfunction
task automatic put(input [23:0] a, input [15:0] d, input [1:0] be); begin
	if (be[0]) shadow[a][7:0] = d[7:0];
	if (be[1]) shadow[a][15:8] = d[15:8];
end endtask

// ---- port 1. phase 0: the ROM's words, a byte at a time, into port 2's bank; 1: fill port 1's; 2: random traffic; 3: idle
integer q = 0, phase = 0, n = 0, slots = 0, nr1 = 0, nr2 = 0, nw2 = 0, idle = 0;
reg        tk = 0, tr = 0, tc = 0;      // the access in progress: taken, a read, the CPU's
reg [15:0] want = 0, wd = 0, rw;
always @(posedge clk) begin
	if (q == 11) begin                  // the controller takes the request at this edge
		tk = r1 & ready; tr = rnw1; want = shadow[a1]; wd = rnd(0);
		if (phase == 0) begin rw = rom(a1); wd = be1[0] ? {2{rw[7:0]}} : {2{rw[15:8]}}; end
		if (tk && !tr) put(a1, wd, be1);
		if (tk) n = n + 1;
		if (phase == 0 && n == 512) begin phase = 1; n = 0; end
		else if (phase == 1 && n == 256) begin phase = 2; n = 0; end
		if (phase == 2) begin slots = slots + 1; if (slots == N) phase = 3; end
		if (phase == 3) idle = idle + 1;
	end
	if (q == 8 && tk && tr && ready) begin
		nr1 = nr1 + 1;
		if (q1 !== want) fail($sformatf("port 1 read %h, wanted %h", q1, want));
		if (tc && q1c !== want) fail($sformatf("the CPU's copy is %h, wanted %h", q1c, want));
	end
	q <= q == 11 ? 0 : q + 1;
	#1;
	cyc = q == 11;
	if (q == 0) begin
		d1 = wd; cur_cpu = rnd(0); tc = cur_cpu;   // curr_cpu belongs to the access in progress
		case (phase)
			0: begin r1 = 1; rnw1 = 0; a1 = t2[n >> 1]; be1 = n[0] ? 2'b10 : 2'b01; end
			1: begin r1 = 1; rnw1 = 0; a1 = t1[n & 255]; be1 = 2'b11; end
			2: begin r1 = rnd(0) % 4 != 0; rnw1 = rnd(0); a1 = t1[rnd(0) & 255]; be1 = 1 + ($unsigned(rnd(0)) % 3); end
			default: r1 = 0;
		endcase
	end
end

// ---- port 2: the uploaded words in order, then random traffic; an ack comes within two slots
integer k = 0, age = 0, pause = 0;
always @(posedge clk) begin
	if (ready && phase != 0) begin
		if (p2) begin
			age = age + 1;
			if (ack2) begin
				if (rnw2) begin nr2 = nr2 + 1; if (q2 !== shadow[a2]) fail($sformatf("port 2 read %h, wanted %h", q2, shadow[a2])); end
				else begin nw2 = nw2 + 1; put(a2, d2, be2); end
				#1 p2 = 0; pause = $unsigned(rnd(0)) % 30; k = k + 1;
			end else if (age > 24) begin fail("port 2 waits too long"); age = 0; end
		end else if (pause > 0) pause = pause - 1;
		else if (phase < 3) begin
			#1 p2 = 1; age = 0; d2 = rnd(0); be2 = 1 + ($unsigned(rnd(0)) % 3);
			a2 = k < 256 ? t2[k] : t2[rnd(0) & 255]; rnw2 = k < 256 ? 1'b1 : rnd(0);
		end
	end
	if (ready && !chip.mode_set) begin early = early + 1; if (early == 1) fail("ready before the chip is started"); end
end

integer ref0;
initial begin
	#(5 * T + 1234 + ($unsigned(SEED) % 97) * 101) init = 0;
	wait (phase == 3 && !p2); ref0 = chip.refreshes; idle = 0;
	wait (idle == 1000);
	if (chip.refreshes - ref0 < 990) fail($sformatf("%0d refreshes in 1000 idle slots", chip.refreshes - ref0));
	if (bad == 0 && chip.errors == 0 && clash == 0 && nr1 > N / 4 && nr2 > N / 20 && (N < 2000 || nw2 > N / 40))
		$display("PASS P %0d DC %0d DI %0d: %0d and %0d reads, %0d refreshes", P, DC, DI, nr1, nr2, chip.refreshes);
	else $display("FAIL P %0d DC %0d DI %0d: %0d bad, chip %0d, clash %0d, %0d and %0d reads", P, DC, DI, bad, chip.errors, clash, nr1, nr2);
	$finish;
end
initial begin #(64'd17000 * 2 * T); #(64'd16 * (N + 4000) * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
