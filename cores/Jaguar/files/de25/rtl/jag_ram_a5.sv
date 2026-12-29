// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  jag_ram_a5.sv -- the Jaguar core's block RAMs on the DE25-Nano (Agilex 5)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none
// The Jaguar core's RAMs in the forms Quartus Prime Pro infers as M20K (de25/NOTES.md, "Block RAM"). Every module has
// the name, parameters and ports of the DE10 build's (rtl/mem/bram.vhd, rtl/jaguar_common, rtl/Tom), which wrap altsyncram.
// Every array is no_rw_check: a DE10 answer to a read of a word written on the same clock is built in logic around it.
// tb/de25/jag_ram.sh defines JAG_A5_RDW_X: an array read of the word written on that clock then reads X.
`ifdef JAG_A5_RDW_X
`define JAG_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define JAG_RAW(hit, w, v) (v)
`endif

// One port, read data one clock after the address, a write reads its own new data. INIT: a $readmemh file, or "".
module jag_a5_sp #(
	parameter AW   = 8,
	parameter DW   = 8,
	parameter INIT = ""
) (
	input  wire          clk,
	input  wire [AW-1:0] addr,
	input  wire [DW-1:0] d,
	input  wire          we,
	output wire [DW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] q_raw = 0, d_q = 0;
reg          new_q = 0;
integer i;

generate
if (INIT == "") begin : g_zero
	initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
end else begin : g_file
	initial $readmemh(INIT, mem);
end
endgenerate

always @(posedge clk) begin
	if (we) mem[addr] <= d;
	q_raw <= `JAG_RAW(we, DW, mem[addr]);
	new_q <= we;
	d_q   <= d;
end

assign q = new_q ? d_q : q_raw;

endmodule


// rtl/mem/bram.vhd's spram and spram_sz, without the ports the core leaves open (enable, cs).
module spram #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = "",
	parameter mem_name      = "MEM"
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	input  wire [data_width-1:0] data,
	input  wire                  wren,
	output wire [data_width-1:0] q
);

jag_a5_sp #(.AW(addr_width), .DW(data_width), .INIT(mem_init_file)) ram(.clk(clock), .addr(address), .d(data), .we(wren), .q(q));

endmodule


// The core's two spram_sz are ROMs of 2**addr_width words; data and wren are not connected there.
module spram_sz #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter numwords      = 2**addr_width,
	parameter mem_init_file = "",
	parameter mem_name      = "MEM"
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	output wire [data_width-1:0] q
);

generate
if (numwords != 2**addr_width) begin : g_size
	jag_spram_sz_numwords_not_a_power_of_two bad();
end
endgenerate

jag_a5_sp #(.AW(addr_width), .DW(data_width), .INIT(mem_init_file)) ram(.clk(clock), .addr(address), .d({data_width{1'b0}}),
	.we(1'b0), .q(q));

endmodule


// rtl/mem/bram.vhd's dpram: two ports on one clock, each reading its own new data; the other port's write on that
// clock reads as don't care, as on the DE10. No input may be left open (VHDL gave 0).
module dpram #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = ""
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,
	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [data_width-1:0] tdp [0:2**addr_width-1];
reg [data_width-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
reg                  sa = 0, sb = 0;
integer i;

initial for (i = 0; i < 2**addr_width; i = i + 1) tdp[i] = 0;

always @(posedge clock) begin
	if (wren_a) tdp[address_a] <= data_a;
	qa_raw <= `JAG_RAW(wren_a || (wren_b && address_b == address_a), data_width, tdp[address_a]);
	sa <= wren_a;
	fa <= data_a;
end

always @(posedge clock) begin
	if (wren_b) tdp[address_b] <= data_b;
	qb_raw <= `JAG_RAW(wren_b || (wren_a && address_a == address_b), data_width, tdp[address_b]);
	sb <= wren_b;
	fb <= data_b;
end

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

endmodule


// One write port, one read port, one clock: a copy of a bank of _rd64x32.
module jag_a5_sdp #(
	parameter AW = 6,
	parameter DW = 32
) (
	input  wire          clk,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] d,
	input  wire          we,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q = 0
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we) mem[wa] <= d;
	q <= `JAG_RAW(we && wa == ra, DW, mem[ra]);
end

endmodule


// The GPU's and the DSP's register file: two ports that both read and write, registered outputs, a port reads its own
// new data and the other port's old data, and B wins two writes of one word. Agilex 5 has no such true dual-port RAM,
// so each port writes a bank of its own, last_b names the newer bank, and a write lands a clock late, forwarded meanwhile.
module _rd64x32
(
	output wire [31:0] qa,
	output wire [31:0] qb,
	input  wire        nwea,
	input  wire        clka,
	input  wire  [5:0] aa,
	input  wire [31:0] da,
	input  wire        nweb,
	input  wire        clkb,
	input  wire  [5:0] ab,
	input  wire [31:0] db,
	input  wire        sys_clk
);

wire we_b = ~nweb & clkb;
wire we_a = ~nwea & clka & ~((aa == ab) & we_b);

reg         pa_we = 0, pb_we = 0;
reg   [5:0] pa_a = 0, pb_a = 0;
reg  [31:0] pa_d = 0, pb_d = 0;
reg  [63:0] last_b = 0;

always @(posedge sys_clk) begin
	pa_we <= we_a; pa_a <= aa; pa_d <= da;
	pb_we <= we_b; pb_a <= ab; pb_d <= db;
	if (we_a) last_b[aa] <= 1'b0;
	if (we_b) last_b[ab] <= 1'b1;
end

wire [31:0] a_from_a, a_from_b, b_from_a, b_from_b;
jag_a5_sdp bank_a_a(.clk(sys_clk), .wa(pa_a), .d(pa_d), .we(pa_we), .ra(aa), .q(a_from_a));
jag_a5_sdp bank_b_a(.clk(sys_clk), .wa(pb_a), .d(pb_d), .we(pb_we), .ra(aa), .q(a_from_b));
jag_a5_sdp bank_a_b(.clk(sys_clk), .wa(pa_a), .d(pa_d), .we(pa_we), .ra(ab), .q(b_from_a));
jag_a5_sdp bank_b_b(.clk(sys_clk), .wa(pb_a), .d(pb_d), .we(pb_we), .ra(ab), .q(b_from_b));

reg         sel_a = 0, sel_b = 0, fwd_a = 0, fwd_b = 0;
reg  [31:0] fa = 0, fb = 0, r_qa = 0, r_qb = 0;

always @(posedge sys_clk) begin
	sel_a <= last_b[aa];
	sel_b <= last_b[ab];
	fwd_a <= we_a | (pb_we & (pb_a == aa)) | (pa_we & (pa_a == aa));
	fwd_b <= we_b | (pb_we & (pb_a == ab)) | (pa_we & (pa_a == ab));
	fa <= we_a ? da : (pb_we & (pb_a == aa)) ? pb_d : pa_d;
	fb <= we_b ? db : (pb_we & (pb_a == ab)) ? pb_d : pa_d;
	r_qa <= fwd_a ? fa : sel_a ? a_from_b : a_from_a;
	r_qb <= fwd_b ? fb : sel_b ? b_from_b : b_from_a;
end

assign qa = r_qa;
assign qb = r_qb;

endmodule


// The GPU's and the DSP's 1K x 32 RAM: one port, registered output, new data on a write. The DE10's port B was tied off.
module _aba032a
(
	output wire [31:0] z_out,
	output reg         z_oe = 1'b0,
	input  wire [31:0] z_in,
	input  wire        cs,
	input  wire        we,
	input  wire  [9:0] a,
	input  wire        sys_clk
);

wire [31:0] q;
reg  [31:0] r_z = 0;

jag_a5_sp #(.AW(10), .DW(32)) ram(.clk(sys_clk), .addr(a), .d(z_in), .we(~cs & ~we), .q(q));

always @(posedge sys_clk) begin
	r_z  <= q;
	z_oe <= ~cs & we;
end

assign z_out = r_z;

endmodule


// Tom's palette (256 x 16) and line buffer (512 x 16) RAMs: one port, registered output, new data on a write.
module jag_a5_tom #(
	parameter AW = 8
) (
	output wire   [15:0] z_out,
	output reg           z_oe = 1'b0,
	input  wire   [15:0] z_in,
	input  wire          cen,
	input  wire          rw,
	input  wire [AW-1:0] a,
	input  wire          sys_clk
);

wire [15:0] q;
reg  [15:0] r_z = 0;

jag_a5_sp #(.AW(AW), .DW(16)) ram(.clk(sys_clk), .addr(a), .d(z_in), .we(~cen & ~rw), .q(q));

always @(posedge sys_clk) begin
	r_z  <= q;
	z_oe <= ~cen & rw;
end

assign z_out = r_z;

endmodule

module _ab8016a
(
	output wire [15:0] z_out,
	output wire        z_oe,
	input  wire [15:0] z_in,
	input  wire        cen,
	input  wire        rw,
	input  wire  [7:0] a,
	input  wire        sys_clk
);

jag_a5_tom #(.AW(8)) ram(.z_out(z_out), .z_oe(z_oe), .z_in(z_in), .cen(cen), .rw(rw), .a(a), .sys_clk(sys_clk));

endmodule

module _ab8616a
(
	output wire [15:0] z_out,
	output wire        z_oe,
	input  wire [15:0] z_in,
	input  wire        cen,
	input  wire        rw,
	input  wire  [8:0] a,
	input  wire        sys_clk
);

jag_a5_tom #(.AW(9)) ram(.z_out(z_out), .z_oe(z_oe), .z_in(z_in), .cen(cen), .rw(rw), .a(a), .sys_clk(sys_clk));

endmodule

`undef JAG_RAW
`default_nettype wire
