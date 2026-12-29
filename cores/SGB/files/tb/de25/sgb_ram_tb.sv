// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/sgb_ram.sh's bench: de25/rtl/sgb_ram_a5.sv's cores beside plain arrays, in every shape the core uses, random
// traffic on few addresses. The arrays under test read X where the M20K's own answer is undefined.
`timescale 1ns/1ps

module ram_chk #(parameter NAW = 7, NDW = 8, WAW = 7, WDW = 8, OLD = 1, KIND = 0) (input wire clk, output reg [31:0] bad, n);
// KIND 0: sgb_a5_tdp, 1: sgb_a5_lanes, 2: sgb_a5_sp (port A alone)
localparam R = WDW / NDW, LB = NAW - WAW;
reg [NAW-1:0] aa = 0; reg [NDW-1:0] da = 0; reg wa = 0; reg [WAW-1:0] ab = 0; reg [WDW-1:0] db = 0; reg wb = 0;
wire [NDW-1:0] qa; wire [WDW-1:0] qb;
generate
	if (KIND == 0) sgb_a5_tdp #(NAW, NDW, OLD) u(clk, aa, da, wa, qa, ab, db, wb, qb);
	else if (KIND == 1) sgb_a5_lanes #(NAW, NDW, WAW, WDW, OLD) u(clk, aa, da, wa, qa, ab, db, wb, qb);
	else begin sgb_a5_sp #(NAW, NDW) u(clk, aa, da, wa, qa); assign qb = 0; end
endgenerate
reg [NDW-1:0] m [0:2**NAW-1]; reg [NDW-1:0] ea; reg [WDW-1:0] eb; reg ca, cb, both, pca, pcb; reg [NDW-1:0] pea; reg [WDW-1:0] peb; integer i, s, live;
initial begin for (i = 0; i < 2**NAW; i = i + 1) m[i] = 0; bad = 0; n = 0; live = 0; s = NAW * 131 + NDW * 17 + KIND * 7 + OLD; ea = 0; eb = 0; ca = 0; cb = 0; end
function [31:0] narrow(input [WAW-1:0] w, input integer k); narrow = R == 1 ? w : (w << LB) + k; endfunction
always @(negedge clk) begin
	pea = ea; peb = eb; pca = ca; pcb = cb;
	aa = $random(s); ab = $random(s); da = $random(s); db = {$random(s), $random(s)}; wa = $random(s); wb = $random(s);
	if ($random(s) & 1) begin aa = aa & 7; ab = ab & 3; end
	if (KIND == 2) wb = 0;
	// one word written by both ports in one clock is undefined on the DE10 too
	both = wa && wb && (R == 1 ? aa == ab : (aa >> LB) == ab);
	if (both) wa = 0;
	// what a dual-port M20K in the DE10's setting answers: a port's own write reads new, the other's reads old (OLD) or nothing sure
	ca = 1; cb = 1;
	ea = wa ? da : m[aa];
	for (i = 0; i < R; i = i + 1) eb[i*NDW +: NDW] = wb ? db[i*NDW +: NDW] : m[narrow(ab, i)];
	if (!OLD && (R == 1 ? aa == ab : (aa >> LB) == ab)) begin if (wb) ca = 0; if (wa) cb = 0; end
	if (wa) m[aa] = da;
	if (wb) for (i = 0; i < R; i = i + 1) m[narrow(ab, i)] = db[i*NDW +: NDW];
	// the answers to the last posedge, with the next address already there
	#1; live = live + 1;
	if (live > 2) begin
		if (pca) begin n = n + 1; if (qa !== pea) bad = bad + 1; end
		if (pcb && KIND != 2) begin n = n + 1; if (qb !== peb) bad = bad + 1; end
	end
end
endmodule

module sgb_ram_tb;
reg clk = 0; always #5 clk = ~clk;
localparam N = 9;
wire [31:0] b [0:N-1], n [0:N-1];
ram_chk #(7, 8, 7, 8, 1, 0)     oam   (clk, b[0], n[0]);   // Game Boy OAM, DSP registers
ram_chk #(7, 16, 7, 16, 1, 0)   brr   (clk, b[1], n[1]);
ram_chk #(16, 8, 16, 8, 1, 0)   cram  (clk, b[2], n[2]);   // cartridge RAM
ram_chk #(11, 8, 10, 16, 1, 1)  tile  (clk, b[3], n[3]);   // ICD2
ram_chk #(8, 16, 7, 32, 1, 1)   ppu   (clk, b[4], n[4]);   // PPU OAM
ram_chk #(16, 8, 15, 16, 0, 1)  aram  (clk, b[5], n[5]);
ram_chk #(17, 8, 17, 8, 0, 0)   wram  (clk, b[6], n[6]);
ram_chk #(15, 8, 15, 8, 0, 0)   vram  (clk, b[7], n[7]);
ram_chk #(12, 8, 12, 8, 0, 2)   single(clk, b[8], n[8]);
integer k, f = 0;
initial begin
	#2000000;
	for (k = 0; k < N; k = k + 1) begin $display("shape %0d: %0d reads, %0d wrong", k, n[k], b[k]); if (b[k] != 0 || n[k] < 100000) f = f + 1; end
	if (f == 0) $display("PASS"); else $display("FAIL"); $finish;
end
endmodule
