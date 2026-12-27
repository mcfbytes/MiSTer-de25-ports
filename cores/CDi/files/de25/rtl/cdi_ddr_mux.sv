// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cdi_ddr_mux.sv -- the MPEG decoder's four DDR users on one port, DE25-Nano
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


// Stands in for rtl/vmpeg/ddr_mux4.sv under MISTER_DE25 (de25/NOTES.md, "MPEG decoder memory"). That one gives the port
// to one user until its last word is back; this one passes a command every clock and routes the words by order.
// CONTRACT. x returns read words in command order and takes a command in a clock with read or write up and busy low. A
// user holds its command until its busy is low. Priority a, b, c, d. acquire is not used here. No reset: words on their
// way are always delivered to the user that asked for them, or the order would be lost.
`include "bus.svh"

module cdi_ddr_mux4 (
	input clk,

	ddr_if.to_host   x,

	ddr_if.from_host a,
	ddr_if.from_host b,
	ddr_if.from_host c,
	ddr_if.from_host d
);

wire [3:0] rd = {d.read,  c.read,  b.read,  a.read};
wire [3:0] wr = {d.write, c.write, b.write, a.write};

// the users' order: {user, words}, one entry a read command
localparam LOG = 4;
// Registers, never a block RAM: that one would keep ord_r in its own address register, unknown at power-up and loaded by
// the first pop only, so the first words would go to the wrong user (de25/NOTES.md, "MPEG decoder memory").
(* ramstyle = "logic" *) reg [9:0] ord [0:2**LOG-1];
reg  [LOG:0] ord_w = '0, ord_r = '0;
wire [LOG:0] ord_n = ord_w - ord_r;
wire         ord_ok = !ord_n[LOG];
wire   [9:0] head = ord[ord_r[LOG-1:0]];

// the command register towards x
reg         o_read = 1'b0, o_write = 1'b0;
reg  [28:0] o_addr = '0;
reg  [63:0] o_wdata = '0;
reg   [7:0] o_burst = '0, o_be = '0;
wire        load = !(o_read || o_write) || !x.busy;

wire  [3:0] can = wr | (rd & {4{ord_ok}});
wire  [3:0] pick = can[0] ? 4'b0001 : can[1] ? 4'b0010 : can[2] ? 4'b0100 : can[3] ? 4'b1000 : 4'b0000;
wire  [3:0] take = pick & {4{load}};
wire  [1:0] user = {pick[3] | pick[2], pick[3] | pick[1]};

assign a.busy = !take[0];
assign b.busy = !take[1];
assign c.busy = !take[2];
assign d.busy = !take[3];

wire  [7:0] burst = pick[0] ? a.burstcnt : pick[1] ? b.burstcnt : pick[2] ? c.burstcnt : d.burstcnt;
wire        push = |(take & rd);

always @(posedge clk) begin
	if (load) begin
		o_read  <= |(pick & rd);
		o_write <= |(pick & wr);
		o_burst <= burst;
		o_addr  <= pick[0] ? a.addr       : pick[1] ? b.addr       : pick[2] ? c.addr       : d.addr;
		o_wdata <= pick[0] ? a.wdata      : pick[1] ? b.wdata      : pick[2] ? c.wdata      : d.wdata;
		o_be    <= pick[0] ? a.byteenable : pick[1] ? b.byteenable : pick[2] ? c.byteenable : d.byteenable;
	end
	if (push) begin
		ord[ord_w[LOG-1:0]] <= {user, burst};
		ord_w <= ord_w + 1'd1;
	end
end

assign x.read       = o_read;
assign x.write      = o_write;
assign x.addr       = o_addr;
assign x.wdata      = o_wdata;
assign x.burstcnt   = o_burst;
assign x.byteenable = o_be;
assign x.acquire    = o_read || o_write;

// the words back: the head entry's user takes them until its count is reached
reg  [7:0] got = '0;
wire       last = got + 8'd1 == head[7:0];

always @(posedge clk) if (x.rdata_ready) begin
	got <= last ? 8'd0 : got + 8'd1;
	if (last) ord_r <= ord_r + 1'd1;
end

assign a.rdata = x.rdata;
assign b.rdata = x.rdata;
assign c.rdata = x.rdata;
assign d.rdata = x.rdata;
assign a.rdata_ready = x.rdata_ready && head[9:8] == 2'd0;
assign b.rdata_ready = x.rdata_ready && head[9:8] == 2'd1;
assign c.rdata_ready = x.rdata_ready && head[9:8] == 2'd2;
assign d.rdata_ready = x.rdata_ready && head[9:8] == 2'd3;

endmodule
