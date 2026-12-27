// SPDX-License-Identifier: GPL-3.0-or-later
// The SDRAM controller on a strict chip at pin level (tb/de25/ep_sdram.sh), behind Enterprise.sv's own text for the reset, the
// refresh gate, the start-up copy and the muxes (glue.svh), with ep.v's clock enables (ce.svh) and T80pa's bus cycles.
// A byte must be right at the edge where the Z80 takes it. In order: the copy, RAM filled and used at random, resets that end
// at every age of the refresh counter, a ROM download with bytes 4 clocks apart, a long reset. UP=1 runs rtl/sdram.v at 64 MHz.
`timescale 1ps/1ps
module ep_sdram_tb;
parameter integer T = 10416, P = 5885;               // the controller's clock period; the SDRAM clock's phase
parameter integer DO = 3000, DC = 2300, DI = 1200;   // register to pin; SDRAM clock path less the controller's; pin to register
parameter integer SPEED = 2, N = 40000, SEED = 1;    // SPEED: status[8:7]
parameter integer SHORT = 0, UP = 0;                 // SHORT: only the last 4 KB of the copy
localparam integer R = UP ? 2 : 3;                   // the controller's clock against clock32

reg clock = 0, clock32 = 0; integer dv = 0;
always #(T/2) begin
	clock = ~clock;
	if (clock) begin if (dv == 0) clock32 = 1; if (dv == R / 2 && R == 2) clock32 = 0; dv = (dv + 1) % R; end
	else if (R == 3 && dv == 2) clock32 = 0;         // a duty cycle of one half
end
reg ph = 0; always @(clock) ph <= #(P) clock;
wire clock56 = 0;

reg         power = 0; initial #(T * 40) @(posedge clock32) power <= 1;
wire        ready, reset, iniIo, cecpu;
wire  [1:0] speed = SPEED;
reg         F9 = 1, romIo = 0, romW = 0; reg [26:0] romA = 0; reg [7:0] romD = 0;
wire[127:0] status = 0; wire [1:0] buttons = 0; wire inj_reset = 0;
reg  [21:0] memA2 = 0; reg [7:0] memD2 = 0; reg rdn = 1, wrn = 1, rfsh = 1;
wire        memR2 = !rdn, memW2 = !wrn;
wire [15:0] memA1 = 0; wire [7:0] memQ1;
`include "ce.svh"
`include "glue.svh"
wire  [7:0] memQ2 = rom || ram ? sdrQ[7:0] : 8'hFF;

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA, DQM; wire nCS, nWE, nRAS, nCAS;
wire oe; wire [15:0] o;
generate if (UP) begin : g
	sdram_up dut(.clock(clock), .ready(ready), .reset(power), .rfsh(sdrRf), .rd(sdrRd), .wr(sdrWr), .a(sdrA), .d(sdrD), .q(sdrQ),
		.dramCs(nCS), .dramWe(nWE), .dramRas(nRAS), .dramCas(nCAS), .dramDQM(DQM), .dramDQ(dqf), .dramBA(BA), .dramA(A));
	assign oe = dut.dramWe === 1'b0; assign o = dut.d;
end else begin : g
	sdram dut(.clock(clock), .ready(ready), .reset(power), .refen(refen), .rfsh(sdrRf), .rd(sdrRd), .wr(sdrWr), .a(sdrA), .d(sdrD),
		.q(sdrQ), .dramCs(nCS), .dramWe(nWE), .dramRas(nRAS), .dramCas(nCAS), .dramDQM(DQM), .dramDQ(dqf), .dramBA(BA), .dramA(A));
	assign oe = dut.dq_oe; assign o = dut.dq_out;
end endgenerate

// ---- the pins, delayed to and from the chip
integer clash = 0;
reg early = 0; initial begin #4900 early = 1; #100 early = 0; end   // an edge before the controller's first: the pins' power-up level
reg sdlate = 0; always @(ph) sdlate <= #(DC) ph;
wire sdclk = sdlate | early;
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
event up_; initial #1 ->up_;                          // the power-up values move nothing: take them once
always @(up_, A, BA, nCS, nWE, nRAS, nCAS, DQM) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) DQM; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(oe, o) begin oe_p <= #(DO) oe; o_p <= #(DO) o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
ep_sdram_model #(.REF_GAP(7810000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// a request must not replace the address of one that still waits or has not sent its column
integer over = 0;
generate if (!UP) begin : w
	always @(posedge clock) if (ready && ((sdrRd & ~g.dut.rdd) | (sdrWr & ~g.dut.wrd)) &&
		(g.dut.prd | g.dut.pwr | ((g.dut.t == 1 || g.dut.t == 2) & (g.dut.isrd | g.dut.iswr)))) over = over + 1;
end endgenerate

// ---- the Z80 as T80pa drives it, one step a half T-state: CEN_p in the even ones
function [7:0] romv(input [21:0] i); romv = i * 8'd73 + (i >> 8) * 8'd29 + 8'd11; endfunction   // as the `rom` below
localparam M1 = 0, RD = 1, WR = 2;
reg  [7:0] ref_ [0:4095];                            // 4 KB of RAM in 4 places, then ROM
function [21:0] place(input integer i); place = i < 1024 ? 22'h300000 + i : i < 2048 ? 22'h33FC00 + i : i < 3072 ? 22'h2AAAAA + i * 5 + 22'h100000 : 22'h3FF000 + i; endfunction
integer kind = M1, step = 0, idx = 0, cyc = 0, bad = 0, since = 0, filled = 0, seed = SEED, r;
reg     pol = 0, isrom = 1, fill = 0, garbage = 1;
reg [21:0] pc = 0; reg [7:0] want = 0;
wire p = pecpu && !pol, n = necpu && pol;
task next; begin
	step <= 0; cyc = cyc + 1;
	r = $unsigned($random(seed)) % 8;
	if (since == 5) r = 0;                           // no Z80 instruction goes longer without an opcode fetch, and its refresh
	since = r == 0 || (r < 5 && !fill) ? 0 : since + 1;
	kind <= since == 0 ? M1 : fill || r > 5 ? WR : RD;
	isrom <= fill || r < 2; pc <= $unsigned($random(seed)) % (SHORT ? 4096 : 131072);
	idx <= fill ? (since == 0 ? idx : (idx + 1) % 4096) : $unsigned($random(seed)) % 4096;
end endtask
always @(posedge clock32) if (!reset) begin
	{rdn, wrn, rfsh} <= 3'b111; pol <= 0; step <= 0; kind <= M1; isrom <= 1; pc <= (pc + 1) % (SHORT ? 4096 : 131072);
	memA2 <= 0;
end else if (p | n) begin
	pol <= p; step <= step + 1;
	case (step)
	0: begin                                         // T1: the address, and the byte of a write
		memA2 <= isrom && kind != WR ? pc + (SHORT ? 22'h1F000 : 0) : place(idx);
		want <= isrom && kind != WR ? romv(pc + (SHORT ? 22'h1F000 : 0)) : ref_[idx];
		if (kind == WR) begin want = $random(seed); memD2 <= want; end
		rfsh <= 1;
	end
	1: if (kind != WR) rdn <= 0;
	3: if (kind == WR) begin wrn <= 0; ref_[idx] <= memD2; filled = filled + fill; end
	4: if (kind == M1) begin
		if (!garbage && memQ2 !== want) begin bad = bad + 1; if (bad < 6) $display("BENCH M1 %h: %h, wanted %h at %0t", memA2, memQ2, want, $time); end
		rdn <= 1; rfsh <= 0; memA2 <= pc ^ 22'h155;      // the refresh address
	end
	5: if (kind != M1) begin
		if (kind == RD && !garbage && memQ2 !== want) begin bad = bad + 1; if (bad < 6) $display("BENCH RD %h: %h, wanted %h at %0t", memA2, memQ2, want, $time); end
		{rdn, wrn} <= 2'b11; next;
	end
	6: rfsh <= 1;
	7: next;
	default: ;
	endcase
end

// ---- the run
integer i, k, copied = 0, loaded = 0;
integer copybad = 0;
function [23:0] chipa(input [21:0] x); chipa = {2'b00, x[12:0], x[21:13]}; endfunction   // the model's {bank, row, column}
initial begin
	if (SHORT) begin @(posedge ready); @(negedge clock32) ic = {1'b0, 17'h1F000, 1'b0}; end
	wait (!iniIo); repeat (40) @(posedge clock32);
	for (i = SHORT ? 'h1F000 : 0; i < 'h20000; i = i + 1) if (chip.mem[chipa(i)][7:0] !== romv(i)) copybad = copybad + 1;
	// from here on every byte counts: fill the RAM, then use it
	F9 <= 0; repeat (30) @(posedge clock32); fill = 1; idx = 0; F9 <= 1; repeat (10) @(posedge clock32); garbage = 0; filled = 0;
	wait (filled >= 4100); fill = 0; cyc = 0;
	wait (cyc >= N);
	// resets: each ends one clock32 later than the last against the refresh counter
	for (k = 0; k < (UP ? 4 : 520); k = k + 1) begin
		F9 <= 0; repeat (260 + k) @(posedge clock32); F9 <= 1;
		repeat (60 * (SPEED == 2 ? 1 : 4) + k % 7) @(posedge clock32);
	end
	// a ROM download at the fastest pace that the framework's player can make, and faster
	if (!UP) begin
		@(posedge clock32) romIo <= 1; repeat (20) @(posedge clock32);
		for (k = 0; k < 20000; k = k + 1) begin
			romA <= k; romD <= romv(k) ^ 8'h5A; romW <= 1; @(posedge clock32) romW <= 0; repeat (3) @(posedge clock32);
		end
		repeat (40) @(posedge clock32);
		for (k = 0; k < 20000; k = k + 1) if (chip.mem[chipa(k)][7:0] !== (romv(k) ^ 8'h5A)) loaded = loaded + 1;
		for (k = 0; k < 20000; k = k + 1) begin
			romA <= k; romD <= romv(k); romW <= 1; @(posedge clock32) romW <= 0; repeat (4) @(posedge clock32);
		end
		romA <= 27'h1FFFF; @(posedge clock32) romIo <= 0;
		repeat (4000) @(posedge clock32);
	end
	F9 <= 0; repeat (64000) @(posedge clock32); F9 <= 1; cyc = 0; wait (cyc >= 2000);
	if (bad == 0 && copybad == 0 && loaded == 0 && chip.errors == 0 && clash == 0 && over == 0)
		$display("PASS SPEED %0d P %0d DC %0d DI %0d: %0d reads, %0d writes, longest refresh gap %0d ns", SPEED, P, DC, DI, chip.reads, chip.writes, chip.worst / 1000);
	else $display("FAIL SPEED %0d P %0d DC %0d DI %0d: %0d bytes, %0d of the copy, %0d of the download, chip %0d, clash %0d, overrun %0d",
		SPEED, P, DC, DI, bad, copybad, loaded, chip.errors, clash, over);
	$finish;
end
initial begin #(64'd300_000_000_000); $display("FAIL SPEED %0d: no end after 300 ms", SPEED); $finish; end
endmodule

// stand-ins for the block RAMs of the text in glue.svh
module rom #(parameter KB = 0)(input wire clock, input wire [16:0] a, output reg [7:0] q);
always @(posedge clock) q <= a * 8'd73 + (a >> 8) * 8'd29 + 8'd11;
endmodule
module dprs #(parameter KB = 0)(input wire clock1, input wire [15:0] a1, output wire [7:0] q1, input wire clock2, input wire [15:0] a2,
	input wire [7:0] d2, input wire w2);
assign q1 = 0;
endmodule
