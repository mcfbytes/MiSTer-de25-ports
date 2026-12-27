// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_ram_a5.sv -- the 3DO core's RAM primitives on the DE25-Nano (Agilex 5)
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

// The core names altdpram and altsyncram in place and has dpram_dif in VHDL. Under MISTER_DE25 it uses these instead, in
// the forms Quartus Prime Pro infers (de25/NOTES.md, "Block RAM"). Every RAM starts at zero, as on the DE10-Nano.

// altdpram as the core uses it: an MLAB written on inclock and read without a clock; one memory a byte enable and 32 words.
module p3do_dpram #(
	parameter width                              = 1,
	parameter widthad                            = 1,
	parameter width_byteena                      = 1,
	parameter outdata_reg                        = "UNREGISTERED",
	parameter rdaddress_reg                      = "UNREGISTERED",
	// set by the core, without effect here
	parameter byte_size                          = 8,
	parameter indata_aclr                        = "OFF",
	parameter indata_reg                         = "INCLOCK",
	parameter intended_device_family             = "",
	parameter lpm_type                           = "",
	parameter outdata_aclr                       = "OFF",
	parameter power_up_uninitialized             = "FALSE",
	parameter ram_block_type                     = "MLAB",
	parameter rdaddress_aclr                     = "OFF",
	parameter rdcontrol_aclr                     = "OFF",
	parameter rdcontrol_reg                      = "UNREGISTERED",
	parameter read_during_write_mode_mixed_ports = "CONSTRAINED_DONT_CARE",
	parameter wraddress_aclr                     = "OFF",
	parameter wraddress_reg                      = "INCLOCK",
	parameter wrcontrol_aclr                     = "OFF",
	parameter wrcontrol_reg                      = "INCLOCK"
) (
	input  wire                     inclock,
	input  wire [width-1:0]         data,
	input  wire [widthad-1:0]       wraddress,
	input  wire                     wren,
	input  wire [width_byteena-1:0] byteena,
	input  wire [widthad-1:0]       rdaddress,
	output wire [width-1:0]         q,
	// tied by the core, without effect here
	input  wire                     outclock, aclr, inclocken, outclocken, rdaddressstall, wraddressstall, rden
);

localparam BW = width / width_byteena;

genvar k, r;
generate
if (outdata_reg != "UNREGISTERED" || rdaddress_reg != "UNREGISTERED") begin : g_bad
	p3do_dpram_registered_read_not_supported bad();
end
for (k = 0; k < width_byteena; k = k + 1) begin : g_lane
	wire we = wren & byteena[k];
	if (widthad > 5) begin : g_rows
		wire [BW-1:0] row_q [0:2**(widthad-5)-1];
		for (r = 0; r < 2**(widthad-5); r = r + 1) begin : g_row
			p3do_mlab #(.W(BW), .AW(5)) ram (.clk(inclock), .we(we && wraddress[widthad-1:5] == r), .d(data[k*BW +: BW]),
				.wa(wraddress[4:0]), .ra(rdaddress[4:0]), .q(row_q[r]));
		end
		assign q[k*BW +: BW] = row_q[rdaddress[widthad-1:5]];
	end else begin : g_one
		p3do_mlab #(.W(BW), .AW(widthad)) ram (.clk(inclock), .we(we), .d(data[k*BW +: BW]), .wa(wraddress), .ra(rdaddress),
			.q(q[k*BW +: BW]));
	end
end
endgenerate

endmodule


// One MLAB row of up to 32 words: written on the clock, read without one, 0 at power-up. A module of its own, as Quartus
// Prime Pro builds an array declared inside a for-generate of registers (de25/NOTES.md, "Block RAM").
module p3do_mlab #(
	parameter W  = 8,
	parameter AW = 5
) (
	input  wire          clk,
	input  wire          we,
	input  wire [W-1:0]  d,
	input  wire [AW-1:0] wa,
	input  wire [AW-1:0] ra,
	output wire [W-1:0]  q
);

`ifdef ALTERA_RESERVED_QIS
// Quartus: named, since only CONSTRAINED_DONT_CARE times the path from a write to its read in the next clock.
altdpram #(
	.width                              (W),
	.widthad                            (AW),
	.width_byteena                      (1),
	.indata_reg                         ("INCLOCK"),
	.wraddress_reg                      ("INCLOCK"),
	.wrcontrol_reg                      ("INCLOCK"),
	.rdaddress_reg                      ("UNREGISTERED"),
	.rdcontrol_reg                      ("UNREGISTERED"),
	.outdata_reg                        ("UNREGISTERED"),
	.indata_aclr                        ("OFF"),
	.wraddress_aclr                     ("OFF"),
	.wrcontrol_aclr                     ("OFF"),
	.rdaddress_aclr                     ("OFF"),
	.rdcontrol_aclr                     ("OFF"),
	.outdata_aclr                       ("OFF"),
	.ram_block_type                     ("MLAB"),
	.read_during_write_mode_mixed_ports ("CONSTRAINED_DONT_CARE"),
	.intended_device_family             ("Agilex 5"),
	.lpm_type                           ("altdpram")
) u_mlab (
	.inclock   (clk),
	.wren      (we),
	.data      (d),
	.wraddress (wa),
	.byteena   (1'b1),
	.rdaddress (ra),
	.q         (q)
);
`else
reg [W-1:0] mlab_mem [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mlab_mem[i] = {W{1'b0}};
always @(posedge clk) if (we) mlab_mem[wa] <= d;
assign q = mlab_mem[ra];
`endif

endmodule


// One writing and one reading port, each on its own clock, in M20K.
module p3do_sdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          wclk,
	input  wire          we,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] wdata,
	input  wire          rclk,
	input  wire [AW-1:0] raddr,
	output reg  [DW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] sdp_mem [0:2**AW-1];
integer i;
initial begin
	q = {DW{1'b0}};
	for (i = 0; i < 2**AW; i = i + 1) sdp_mem[i] = {DW{1'b0}};
end
always @(posedge wclk) if (we) sdp_mem[waddr] <= wdata;
always @(posedge rclk) q <= sdp_mem[raddr];

endmodule


// Two ports that read and write on one clock, in M20K; a write reads its own new data. A port that reads the word the
// other port writes in the same clock gets an unknown value: the callers keep that apart or bypass it.
module p3do_tdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] data_a,
	input  wire          we_a,
	output reg  [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] data_b,
	input  wire          we_b,
	output reg  [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] tdp_mem [0:2**AW-1];
integer i;
initial begin
	q_a = {DW{1'b0}};
	q_b = {DW{1'b0}};
	for (i = 0; i < 2**AW; i = i + 1) tdp_mem[i] = {DW{1'b0}};
end
always @(posedge clk)
	if (we_a) begin tdp_mem[addr_a] <= data_a; q_a <= data_a; end
	else q_a <= tdp_mem[addr_a];
always @(posedge clk)
	if (we_b) begin tdp_mem[addr_b] <= data_b; q_b <= data_b; end
	else q_b <= tdp_mem[addr_b];

endmodule


// bram.vhd's dpram_dif in the core's two shapes: equal widths with two writing ports (tmpram), and a 16-bit writing
// port A with an 8-bit reading port B, the low byte first (disc_toc, disc_data). enable_* and cs_* are never connected.
module dpram_dif #(
	parameter addr_width_a = 8,
	parameter data_width_a = 8,
	parameter addr_width_b = 8,
	parameter data_width_b = 8
) (
	input  wire                    clock,
	input  wire [addr_width_a-1:0] address_a,
	input  wire [data_width_a-1:0] data_a,
	input  wire                    wren_a,
	output wire [data_width_a-1:0] q_a,
	input  wire [addr_width_b-1:0] address_b,
	input  wire [data_width_b-1:0] data_b,
	input  wire                    wren_b,
	output wire [data_width_b-1:0] q_b
);

generate
if (addr_width_a == addr_width_b && data_width_a == data_width_b) begin : g_same
	p3do_tdp #(.AW(addr_width_a), .DW(data_width_a)) ram (.clk(clock),
		.addr_a(address_a), .data_a(data_a), .we_a(wren_a), .q_a(q_a),
		.addr_b(address_b), .data_b(data_b), .we_b(wren_b), .q_b(q_b));
end
else if (data_width_a == 2*data_width_b && addr_width_b == addr_width_a + 1) begin : g_half
	wire [data_width_a-1:0] w;
	reg                     hi = 1'b0;
	always @(posedge clock) hi <= address_b[0];
	p3do_sdp #(.AW(addr_width_a), .DW(data_width_a)) ram (.wclk(clock), .we(wren_a), .waddr(address_a), .wdata(data_a),
		.rclk(clock), .raddr(address_b[addr_width_b-1:1]), .q(w));
	assign q_b = hi ? w[data_width_b +: data_width_b] : w[0 +: data_width_b];
	assign q_a = {data_width_a{1'b0}};
end
else begin : g_bad
	p3do_dpram_dif_form_not_supported bad();
end
endgenerate

endmodule

`default_nettype wire
