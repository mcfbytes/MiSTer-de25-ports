// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sms_ram_a5.sv -- the SMS core's RAMs on the DE25-Nano (Agilex 5)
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

// The forms the SNES port runs on the board (its snes_a5_sp and snes_a5_tdp), with a fill value. tb/de25/sms_ram.sh
// defines SMS_A5_RDW_X: an array read of the word written in that clock then reads X, as no_rw_check allows.
`ifdef SMS_A5_RDW_X
`define SMS_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define SMS_RAW(hit, w, v) (v)
`endif

// one port: read data one clock after the address, a write reads its own new data
module sms_a5_sp #(
	parameter AW = 8,
	parameter DW = 8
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

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we) mem[addr] <= d;
	q_raw <= `SMS_RAW(we, DW, mem[addr]);
	new_q <= we;
	d_q   <= d;
end

assign q = new_q ? d_q : q_raw;

endmodule


// two ports on one clock, each reading its own new data. The other port's write in that clock: OLD=0 leaves the
// answer to the block (the DE10's DONT_CARE), OLD=1 gives the old word.
module sms_a5_tdp #(
	parameter AW   = 8,
	parameter DW   = 8,
	parameter OLD  = 0,
	parameter FILL = 0
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
reg          sa = 0, sb = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = FILL;

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

generate
if (OLD == 0) begin : g_dc
	always @(posedge clk) begin
		if (we_a) mem[addr_a] <= d_a;
		qa_raw <= `SMS_RAW(we_a || (we_b && addr_b == addr_a), DW, mem[addr_a]);
		sa <= we_a;
		fa <= d_a;
	end

	always @(posedge clk) begin
		if (we_b) mem[addr_b] <= d_b;
		qb_raw <= `SMS_RAW(we_b || (we_a && addr_a == addr_b), DW, mem[addr_b]);
		sb <= we_b;
		fb <= d_b;
	end
end else begin : g_old
	reg [AW-1:0] pa_addr = 0, pb_addr = 0;
	reg [DW-1:0] pa_d = 0, pb_d = 0;
	reg          pa_we = 0, pb_we = 0;
	// writes land a clock late and are forwarded meanwhile; of two to one word, B's lands (undefined on the DE10)
	wire         pa_lands = pa_we && !(pb_we && pb_addr == pa_addr);

	always @(posedge clk) begin
		pa_we <= we_a; pa_addr <= addr_a; pa_d <= d_a;
		pb_we <= we_b; pb_addr <= addr_b; pb_d <= d_b;
	end

	always @(posedge clk) begin
		if (pa_lands) mem[pa_addr] <= pa_d;
		qa_raw <= `SMS_RAW((pa_lands && pa_addr == addr_a) || (pb_we && pb_addr == addr_a), DW, mem[addr_a]);
		sa <= 1'b1;
		if (we_a)                                fa <= d_a;
		else if (pb_we && pb_addr == addr_a)     fa <= pb_d;
		else if (pa_we && pa_addr == addr_a)     fa <= pa_d;
		else                                     sa <= 1'b0;
	end

	always @(posedge clk) begin
		if (pb_we) mem[pb_addr] <= pb_d;
		qb_raw <= `SMS_RAW((pa_lands && pa_addr == addr_b) || (pb_we && pb_addr == addr_b), DW, mem[addr_b]);
		sb <= 1'b1;
		if (we_b)                                fb <= d_b;
		else if (pb_we && pb_addr == addr_b)     fb <= pb_d;
		else if (pa_we && pa_addr == addr_b)     fb <= pa_d;
		else                                     sb <= 1'b0;
	end
end
endgenerate

endmodule


// rtl/spram.vhd's port names, for SMS.sv's two
module sms_a5_spram #(
	parameter AW = 13
) (
	input  wire          clock,
	input  wire [AW-1:0] address,
	input  wire    [7:0] data,
	input  wire          wren,
	output wire    [7:0] q
);

sms_a5_sp #(.AW(AW), .DW(8)) ram(.clk(clock), .addr(address), .d(data), .we(wren), .q(q));

endmodule


// rtl/dpram.vhd's port names for SMS.sv's save RAM (both its clocks are clk_sys); FILL is rtl/nvram_ff.mif's $FF
module sms_a5_nvram #(
	parameter AW   = 15,
	parameter FILL = 8'hFF
) (
	input  wire          clock_a,
	input  wire [AW-1:0] address_a,
	input  wire    [7:0] data_a,
	input  wire          wren_a,
	output wire    [7:0] q_a,
	input  wire          clock_b,
	input  wire [AW-1:0] address_b,
	input  wire    [7:0] data_b,
	input  wire          wren_b,
	output wire    [7:0] q_b
);

sms_a5_tdp #(.AW(AW), .DW(8), .OLD(0), .FILL(FILL)) ram(.clk(clock_a),
	.addr_a(address_a), .d_a(data_a), .we_a(wren_a), .q_a(q_a),
	.addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b));

endmodule

`default_nettype wire
