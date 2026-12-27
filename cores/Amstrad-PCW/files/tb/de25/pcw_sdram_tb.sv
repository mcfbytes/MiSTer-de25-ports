// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv on a strict chip at pin level, driven as pcw_core.sv drives it: the real rtl/ce_generator.sv, and
// T80pa's strobes and wait (rtl/T80/T80pa.vhd, the process at its end) in Verilog. Every byte read is compared where the
// Z80 takes it, and the whole chip at the end (tb/de25/pcw_sdram.sh).
`timescale 1ps/1ps
module pcw_sdram_tb;
parameter integer T = 15625, P = 11500;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer SPEED = 0, N = 60000, SEED = 1;    // the OSD's clock speed, machine cycles
parameter integer PF = 1, PR = 1, PW = 2, PS = 90;   // weights of fetch, read, write; percent of accesses above 256 KB
parameter integer GAP = 0;                            // 1: long quiet spells, then a few accesses close together (an idle refresh is in their way)

// `pre`: two SDRAM clocks before clk_sys's first edge, so that the chip sees the pins' power-up level
reg clk = 0, pre = 0;
initial begin repeat (4) #(T/2) pre = ~pre; forever #(T/2) clk = ~clk; end
reg sdclk = 0; always @(clk, pre) sdclk <= #(P + DC) clk | pre;
reg locked = 0, reset = 1;

// ---- pcw_core.sv's text round the controller
wire cen_p, cen_n;
ce_generator ce(.clk(clk), .reset(reset), .overclock(SPEED[1:0]), .cpu_ce_p(cen_p), .cpu_ce_n(cen_n), .sdram_clk_ref(),
	.ce_16mhz(), .ce_4mhz(), .ce_1mhz(), .ce_2mhz());
reg  [20:0] A = 0;
reg   [7:0] cpudo = 0;
reg         mreq = 1, rdn = 1, wrn = 1;
wire        ready;
wire  [7:0] dout;
wire        acc = |A[20:18];
wire        memr = rdn | mreq, memw = wrn | mreq;
reg   [1:0] tstate = 0; reg cen_last = 0;
always @(posedge clk) begin
	cen_last <= cen_p;
	if (reset) tstate <= 0; else if (~cen_last & cen_p) tstate <= tstate + 1'b1;
end
wire WAIT_n = (mreq || tstate == 2'b01) && ~(acc & ~mreq & ~ready);

wire [15:0] dqf; wire [12:0] SA; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.init(~locked), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(SA), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE),
	.addr({4'd0, A}), .dout(dout), .din(cpudo), .we(~memw & acc), .rd(~memr & acc), .ready(ready));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(SA, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) SA; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
initial #1 begin   // the power-up level, which makes no event
	A_p = SA; BA_p = BA; DQM_p = {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} = {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
pcw_sdram_model chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- contents
function [15:0] pat(input [19:0] i); pat = i[15:0] * 16'd40503 ^ {i[19:16], 12'h5a3}; endfunction
reg [7:0] ref_ [0:(1<<21)-1];
integer i, bad = 0, seed = SEED, reads = 0, writes = 0, cycles = 0, depth = 0, clocks = 0;
// the chip's word {col, row} holds bytes {addr[20:14], addr[13:1], addr[0]}
initial for (i = 0; i < (1 << 20); i = i + 1) begin chip.mem[i] = pat(i); {ref_[2 * i + 1], ref_[2 * i]} = pat(i); end
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask
function integer rnd(input integer n); rnd = $unsigned($random(seed)) % n; endfunction

// ---- the Z80's bus
localparam F = 0, R = 1, W = 2;
integer k = F;
reg [2:0] TS = 1; reg pol = 0;
reg [7:0] d = 0;
integer quiet = 0, burst = 0, aim = 0;
task automatic newcycle; integer r; reg same; begin
	cycles = cycles + 1; r = rnd(PF + PR + PW);
	same = GAP != 0 && k == W && acc && rnd(2) == 0;   // straight back to the byte just written
	k = r < PF ? F : r < PF + PR ? R : W;
	if (quiet > 0) begin quiet = dut.refresh_count > aim ? 0 : quiet - 1; if (quiet == 0) burst = 2 + rnd(6); end
	else if (burst > 0) burst = burst - 1;
	else if (GAP != 0) begin quiet = 100; aim = 440 + rnd(50); end
	if (same) A <= A;
	else if (quiet > 0 || rnd(100) >= PS) A <= rnd(1 << 18);
	else if (rnd(8) == 0) A <= (1 << 18) + rnd(7 << 18);
	else A <= (rnd(2) ? 5 << 18 : 1 << 18) + (rnd(2) << 14) + rnd(64);   // often the same word again
	cpudo <= rnd(256); TS <= 1;
end endtask
task automatic take; begin
	reads = reads + 1;
	if (dout !== ref_[A]) fail($sformatf("read %h: %h, wanted %h", A, dout, ref_[A]));
end endtask
always @(posedge clk) begin
	clocks = clocks + 1;
	if (dut.wn > depth) depth = dut.wn;
	if (dut.we_rise && dut.wn == 2 && !dut.take_wr) fail("a third write while two wait");
	if (reset) begin mreq <= 1; rdn <= 1; wrn <= 1; pol <= 0; TS <= 1; end
	else if (cen_p && !pol) begin
		pol <= 1;
		if (k == F && TS == 2) begin
			mreq <= 1; rdn <= 1;
			if (acc) take;                                  // the opcode is latched here
			A <= rnd(1 << 21);                              // the refresh address
		end
		if (TS == (k == F ? 4 : 3)) newcycle; else TS <= TS + 1'd1;
	end
	else if (cen_n && pol) begin
		pol <= TS == 2 ? ~WAIT_n : 1'b0;
		if (k == F) case (TS)
			1: begin rdn <= 0; mreq <= 0; end
			3: begin rdn <= 1; mreq <= 0; end
			4: mreq <= 1;
			default: ;
		endcase
		else case (TS)
			1: begin mreq <= 0; rdn <= k == W; end
			2: begin
				wrn <= k != W;                                  // also in a wait: the write goes out while the Z80 stands
				if (k == W && wrn) begin ref_[A] = acc ? cpudo : ref_[A]; writes = writes + 1; end
			end
			3: begin if (k == R && acc) take; wrn <= 1; rdn <= 1; mreq <= 1; end
			default: ;
		endcase
	end
end

initial begin
	#(5 * T + 1234 + ($unsigned(SEED) % 97) * 1111) locked = 1;
	wait (ready); repeat (3) @(posedge clk); #1 reset = 0; clocks = 0;
	wait (cycles >= N); #1 reset = 1; i = clocks;
	repeat (100) @(posedge clk);
	if (!ready || dut.wn != 0) fail("not idle at the end");
	for (k = 0; k < (1 << 20); k = k + 1) if (chip.mem[k] !== {ref_[2 * k + 1], ref_[2 * k]}) begin
		fail($sformatf("the chip's word %h is %h, wanted %h", k, chip.mem[k], {ref_[2 * k + 1], ref_[2 * k]}));
	end
	if (bad == 0 && chip.errors == 0 && clash == 0 && reads > 100 && writes > 100)
		$display("PASS speed %0d P %0d DC %0d DI %0d: %0d cycles in %0d clocks, %0d reads, %0d writes, queue %0d, longest refresh gap %0d ns",
			SPEED, P, DC, DI, N, i, reads, writes, depth, chip.worst / 1000);
	else $display("FAIL speed %0d P %0d DC %0d DI %0d, %0d clocks: %0d bad, chip %0d, clash %0d, %0d reads, %0d writes", SPEED, P, DC, DI, i, bad, chip.errors, clash, reads, writes);
	$finish;
end
initial begin #(64'd40000 * T); #(64'd400 * N * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
