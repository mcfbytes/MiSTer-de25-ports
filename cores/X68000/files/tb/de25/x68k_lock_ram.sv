// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_cache.sh and x68k_regs.sh: the RAMs under both netlists. Upstream's altsyncram entities are plain two-clock
// memories. The port's x68k_ram_a5.sv is the real text; only the two primitives under it are here.
`timescale 1ns/1ps
// upstream: CACHEMEMN, gpram and sprreg. A port that writes reads its own new data; the other port reads the old word
module up_tdp #(parameter AW = 8, DW = 8) (input wire [AW-1:0] aa, ab, input wire ca, cb, input wire [DW-1:0] da, db,
	input wire wa, wb, output reg [DW-1:0] qa = 0, qb = 0);
reg [DW-1:0] mem [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
// two writes to one word at one edge are undefined on both boards: port b's stays in both models, and it is counted
wire ww = wa && wb && aa == ab && !x68k_lock_tb.mid;
always @(posedge ca) begin if (ww) x68k_lock_tb.both(DW); else if (wa) mem[aa] <= da; qa <= wa ? da : mem[aa]; end
always @(posedge cb) begin if (wb) mem[ab] <= db; qb <= wb ? db : mem[ab]; end
endmodule
module CACHEMEMN #(parameter awidth = 8, dwidth = 8) (input wire [awidth-1:0] address_a, address_b, input wire clock_a, clock_b,
	input wire [dwidth-1:0] data_a, data_b, input wire wren_a, wren_b, output wire [dwidth-1:0] q_a, q_b);
up_tdp #(awidth, dwidth) r(address_a, address_b, clock_a, clock_b, data_a, data_b, wren_a, wren_b, q_a, q_b);
endmodule
module gpram (input wire [6:0] address_a, address_b, input wire clock_a, clock_b, input wire [7:0] data_a, data_b,
	input wire wren_a, wren_b, output wire [7:0] q_a, q_b);
up_tdp #(7, 8) r(address_a, address_b, clock_a, clock_b, data_a, data_b, wren_a, wren_b, q_a, q_b);
endmodule
module sprreg (input wire [6:0] address_a, address_b, input wire clock_a, clock_b, input wire [7:0] data_a, data_b,
	input wire wren_a, wren_b, output wire [7:0] q_a, q_b);
up_tdp #(7, 8) r(address_a, address_b, clock_a, clock_b, data_a, data_b, wren_a, wren_b, q_a, q_b);
endmodule
// both netlists: a written word read at the same edge is undefined on both boards, so both give the old one
module CACHEMEMWN #(parameter awidth = 8, ramtype = "AUTO") (input wire [15:0] data, input wire [awidth-1:0] rdaddress,
	input wire rdclock, input wire [awidth-1:0] wraddress, input wire wrclock, wren, output reg [15:0] q = 0);
reg [15:0] mem [0:2**awidth-1];
integer i;
initial for (i = 0; i < 2**awidth; i = i + 1) mem[i] = 0;
always @(posedge wrclock) if (wren) mem[wraddress] <= data;
always @(posedge rdclock) q <= mem[rdaddress];
endmodule

// the port's true dual port (de25/rtl/ram_a5.sv has it as an inferred RAM). At the edge in the middle of a 40 MHz
// period a word that port a writes is undefined on port b: a random one here, where upstream's keeps the old word
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (input wire clock, input wire [ABITS-1:0] address_a,
	input wire [BYTES*BSIZE-1:0] data_a, input wire wren_a, input wire [BYTES-1:0] byteena_a, output reg [BYTES*BSIZE-1:0] q_a = 0,
	input wire [ABITS-1:0] address_b, input wire [BYTES*BSIZE-1:0] data_b, input wire wren_b, input wire [BYTES-1:0] byteena_b,
	output reg [BYTES*BSIZE-1:0] q_b = 0);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1];
integer i;
initial for (i = 0; i < 2**ABITS; i = i + 1) mem[i] = 0;
always @(posedge clock) begin
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
	q_a <= wren_a ? data_a : mem[address_a];
	q_b <= wren_b ? data_b : mem[address_b];
	if (wren_a && !wren_b && address_a == address_b && x68k_lock_tb.mid) begin
		q_b <= $random;
		x68k_lock_tb.undef(BSIZE);
	end
	// at a common edge upstream's output is undefined for the whole period; here it is the new word after the middle edge
	if (wren_a && !wren_b && address_a == address_b && !x68k_lock_tb.mid) x68k_lock_tb.same(BSIZE);
end
endmodule
