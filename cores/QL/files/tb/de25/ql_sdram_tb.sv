// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv as the DE25 build reads it, on a strict chip at pin level, beside the DE10's text on a second chip whose bus keeps
// its last level, as the DE10's wires do. The CPU side is a 68000's: strobes, bytes, long words, writes whose data strobes
// come late. Every read is checked, and every command and dtack must fall in the clock the DE10's text puts it in.
// UP=1 takes the keeper away: the DE10's text must then fail, because it lets go of the data before WRITE.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module ql_sdram_tb;
parameter integer T = 11904, P = 7440;               // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer N = 20000, SEED = 1, T_AC = 8000, FAST = 1, UP = 0;

// the chip's clock comes first: its first edge finds the pins at their power-up level
reg clk = 0; initial begin #(4 * T); forever #(T/2) clk = ~clk; end
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;
initial begin #(2 * T) sdclk = 1; #(T/2) sdclk = 0; end
reg locked = 0;

// ---- refresh request: one clock in 640, moved on the falling edge as in QL.sv
reg [9:0] div = 0; reg refresh = 0;
always @(negedge clk) begin div <= div == 639 ? 10'd0 : div + 10'd1; refresh <= div == 0; end

reg         oe = 0, we = 0, uds = 0, lds = 0;
reg  [23:0] addr = 0;
reg  [15:0] din = 0;
wire        ready, dtack, dtack_u;
wire [15:0] dout, dout_u, dq, dq_u;
wire [12:0] A, A_u; wire [1:0] BA, BA_u; wire nCS, nWE, nRAS, nCAS, QH, QL, nCS_u, nWE_u, nRAS_u, nCAS_u, QH_u, QL_u;
sdram dut(.SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQMH(QH), .SDRAM_DQML(QL), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE),
	.SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(), .init(~locked), .clk(clk), .clk_ph(clk), .ready(ready), .refresh(refresh),
	.din(din), .dout(dout), .addr(addr), .uds(uds), .lds(lds), .oe(oe), .we(we), .dtack(dtack));
sdram_up up(.SDRAM_DQ(dq_u), .SDRAM_A(A_u), .SDRAM_DQMH(QH_u), .SDRAM_DQML(QL_u), .SDRAM_BA(BA_u), .SDRAM_nCS(nCS_u), .SDRAM_nWE(nWE_u),
	.SDRAM_nRAS(nRAS_u), .SDRAM_nCAS(nCAS_u), .SDRAM_CLK(), .init(~locked), .clk(clk), .refresh(refresh),
	.din(din), .dout(dout_u), .addr(addr), .uds(uds), .lds(lds), .oe(oe), .we(we), .dtack(dtack_u));

// ---- the pins, delayed to and from each chip: {nCS nRAS nCAS nWE DQMH DQML BA A}
reg [20:0] pin = {4'hF, 17'd0}, pin_u = {4'hF, 17'd0};
always @(nCS, nRAS, nCAS, nWE, QH, QL, BA, A) pin <= #(DO) {nCS, nRAS, nCAS, nWE, QH, QL, BA, A};
always @(nCS_u, nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u) pin_u <= #(DO) {nCS_u, nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u};
initial #1 begin pin <= #(DO) {nCS, nRAS, nCAS, nWE, QH, QL, BA, A}; pin_u <= #(DO) {nCS_u, nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u}; end
reg [15:0] o_p = 16'hzzzz, o_u = 16'hzzzz, keep = 16'hxxxx;
always @(dut.dq_oe, dut.dq_out) o_p <= #(DO) dut.dq_oe ? dut.dq_out : 16'hzzzz;
always @(up.dq_r) o_u <= #(DO) up.dq_r;
always @(o_u) if (o_u !== 16'hzzzz) keep = o_u;
wire [15:0] c = o_p, cu = o_u;
ql_sdram_model #(.T_AC(T_AC)) chip(.clk(sdclk), .cs_n(pin[20]), .ras_n(pin[19]), .cas_n(pin[18]), .we_n(pin[17]), .dqm(pin[16:15]), .ba(pin[14:13]), .a(pin[12:0]), .dq(c));
ql_sdram_model #(.T_AC(T_AC), .STRICT_INIT(0)) chip_u(.clk(sdclk), .cs_n(pin_u[20]), .ras_n(pin_u[19]), .cas_n(pin_u[18]), .we_n(pin_u[17]), .dqm(pin_u[16:15]), .ba(pin_u[14:13]), .a(pin_u[12:0]), .dq(cu));
assign cu = (UP == 0 && o_u === 16'hzzzz && !chip_u.en) ? keep : 16'hzzzz;
reg en_f = 0, en_u = 0; reg [15:0] d_f, d_u;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
always @(chip_u.en, chip_u.drv) begin en_u <= #(DI) chip_u.en; d_u <= #(DI) chip_u.drv; end
assign dq = en_f ? d_f : 16'hzzzz;
assign dq_u = en_u ? d_u : 16'hzzzz;

// ---- what memory must hold
reg [15:0] shadow [0:(1<<21)-1];
integer i, bad = 0, seed = SEED, lock = 0, clash = 0, nr = 0, nw = 0, worst_r = 0;
function [15:0] pat(input [20:0] n); pat = n[15:0] * 16'd40503 ^ {n[20:16], 11'h5a3}; endfunction
initial for (i = 0; i < (1 << 21); i = i + 1) begin chip.mem[i] = pat(i); chip_u.mem[i] = pat(i); shadow[i] = pat(i); end
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask

// ---- in step with the DE10's text from the first access on
reg run = 0;
always @(posedge clk) begin
	if (run && ({nCS, nRAS, nCAS, nWE, QH, QL, BA, A, dtack} !== {nCS_u, nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u, dtack_u})) begin
		lock = lock + 1; if (lock == 1) fail("not in step with the DE10's text");
	end
	if (run && UP == 0 && dtack && oe && dout !== dout_u) begin lock = lock + 1; if (lock == 1) fail("dout is not the DE10's"); end
	if (!ready && (oe || we)) fail("an access before ready");
end
always @(posedge sdclk) if (chip.en && o_p !== 16'hzzzz) clash = clash + 1;

function integer rnd(input integer lo, input integer hi); rnd = lo + $unsigned($random(seed)) % (hi - lo + 1); endfunction
integer k, m, w;
task rd(input [20:0] a); begin                     // strobes and address together; data taken 2 clocks after dtack, as at Full
	@(posedge clk); #1 addr = a; oe = 1; uds = 1; lds = 1; m = 0;
	@(posedge clk); while (!dtack && m < 1000) begin @(posedge clk); m = m + 1; end
	if (m >= 1000) fail("no dtack for a read");
	if (m > worst_r) worst_r = m;
	repeat (2) @(posedge clk);
	if (dout !== shadow[a]) fail($sformatf("read %h: %h, wanted %h", a, dout, shadow[a]));
	repeat (FAST ? 0 : rnd(0, 20)) @(posedge clk);
	#1 oe = 0; uds = 0; lds = 0; nr = nr + 1;
end endtask
task wt(input [20:0] a, input [15:0] d, input [1:0] ds); begin   // the data strobes come after the address strobe
	@(posedge clk); #1 addr = a; we = 1; din = $random(seed);
	repeat (FAST ? 1 : rnd(1, 24)) @(posedge clk);
	#1 din = d; repeat (FAST ? 1 : rnd(1, 24)) @(posedge clk);
	#1 {uds, lds} = ds; m = 0;
	@(posedge clk); while (!dtack && m < 1000) begin @(posedge clk); m = m + 1; end
	if (m >= 1000) fail("no dtack for a write");
	repeat (2 + (FAST ? 0 : rnd(0, 20))) @(posedge clk);
	#1 we = 0; uds = 0; lds = 0; din = $random(seed); nw = nw + 1;
	if (ds[1]) shadow[a][15:8] = d[15:8];
	if (ds[0]) shadow[a][7:0] = d[7:0];
end endtask

reg [20:0] at = 21'h10000;
initial begin
	#(9 * T + 1234 + ($unsigned(SEED) % 97) * 111) locked = 1;
	wait (ready); repeat (20) @(posedge clk);
	rd(21'd0);                                    // the cache must be empty at power-up
	repeat (1300) @(posedge clk);
	wt(21'h10000, 16'h5AC3, 2'b11);               // the same word in both caches
	repeat (1300) @(posedge clk);                 // both have refreshed and are idle
	#1 run = 1;
	for (k = 0; k < N; k = k + 1) begin
		w = rnd(0, 9);
		// word 0 comes after this loop: the DE10's text marks an empty cache with address 0 (de25/NOTES.md, "Upstream bugs")
		if (w == 0) at = 1 + $unsigned($random(seed)) % ((1 << 21) - 4);
		if (w < 4) begin rd(at); repeat (rnd(1, 3)) @(posedge clk); rd(at + 21'd1); at = at + 21'd2; end
		else if (w < 6) rd(at + rnd(0, 3));
		else if (w < 8) wt(at + rnd(0, 3), $random(seed), 2'b11);
		else wt(at + rnd(0, 3), $random(seed), w == 8 ? 2'b10 : 2'b01);
		if (at > 21'h1FFFF0) at = 21'h10000;
		repeat (rnd(1, FAST ? 3 : 30)) @(posedge clk);
	end
	// word 0 after a byte write, out of step with the DE10's text; the pauses let both controllers finish
	repeat (40) @(posedge clk); #1 run = 0;
	wt(21'd0, 16'h1234, 2'b11); repeat (40) @(posedge clk);
	for (k = 1; k < 3; k = k + 1) begin
		wt(21'd5, 16'hA5C3, 2'b11); repeat (40) @(posedge clk);
		wt(21'd5, 16'h7E81, k); repeat (40) @(posedge clk);
		rd(21'd0); repeat (40) @(posedge clk);
	end
	if (chip.refreshes < ($time - 64'd250000000) / 7812500) fail($sformatf("%0d refreshes are too few", chip.refreshes));
	for (i = 0; i < (1 << 21); i = i + 1) if (chip.mem[i] !== shadow[i]) begin fail($sformatf("word %h: %h, wanted %h", i, chip.mem[i], shadow[i])); i = 1 << 21; end
	if (UP == 0) for (i = 0; i < (1 << 21); i = i + 1) if (chip_u.mem[i] !== shadow[i]) begin fail("the DE10's text with its bus keeper"); i = 1 << 21; end
	if (bad == 0 && chip.errors == 0 && (UP == 0 || chip_u.errors == 0) && clash == 0)
		$display("PASS P %0d DC %0d DI %0d FAST %0d: %0d reads, %0d writes, a read's longest wait %0d clocks", P, DC, DI, FAST, nr, nw, worst_r);
	else $display("FAIL P %0d DC %0d DI %0d FAST %0d UP %0d: %0d bad, %0d out of step, chip %0d, DE10's chip %0d, clash %0d", P, DC, DI, FAST, UP, bad, lock, chip.errors, chip_u.errors, clash);
	$finish;
end
initial begin #(64'd60000 * T); #(64'd400 * N * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
