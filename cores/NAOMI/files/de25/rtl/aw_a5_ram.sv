// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  aw_a5_ram.sv -- the Atomiswave core's named RAMs on the DE25-Nano (Agilex 5)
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

// One write port, one registered read port, one clock, byte enables: an M20K whose colliding read gives the OLD word.
// `en` gates every register, `re` the read alone (RE), OREG adds the block's output register.
module aw_a5_sdp #(
	parameter AW    = 8,
	parameter D     = 2**AW,
	parameter BYTES = 1,
	parameter BSIZE = 8,
	parameter RE    = 0,
	parameter OREG  = 0
) (
	input  wire                   clk,
	input  wire                   en,
	input  wire                   we,
	input  wire [AW-1:0]          wa,
	input  wire [BYTES-1:0]       be,
	input  wire [BYTES*BSIZE-1:0] wd,
	input  wire [AW-1:0]          ra,
	input  wire                   re,
	output wire [BYTES*BSIZE-1:0] q
);
localparam W = BYTES * BSIZE;

`ifdef ALTERA_RESERVED_QIS
generate if (BYTES == 1 && AW <= 5) begin : g_mlab
	(* ramstyle = "MLAB" *) reg [W-1:0] mem [0:D-1];     // a shallow one: 40 bits of 32 words are two MLABs, not a block
	reg [W-1:0] lq, oq;
	always @(posedge clk) begin
		if (en && we) mem[wa] <= wd;
		if (en && (re || !RE)) lq <= mem[ra];
		oq <= lq;
	end
	assign q = OREG ? oq : lq;
end else if (BYTES > 1) begin : g_be
	altera_syncram #(
		.operation_mode("DUAL_PORT"), .width_a(W), .widthad_a(AW), .numwords_a(D), .width_byteena_a(BYTES),
		.byte_size(BSIZE), .width_b(W), .widthad_b(AW), .numwords_b(D), .address_reg_b("CLOCK0"),
		.outdata_reg_b(OREG ? "CLOCK0" : "UNREGISTERED"), .outdata_aclr_b("NONE"), .outdata_sclr_b("NONE"),
		.rdcontrol_reg_b("CLOCK0"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
		.clock_enable_output_b("BYPASS"), .read_during_write_mode_mixed_ports("OLD_DATA"),
		.power_up_uninitialized("FALSE"), .ram_block_type("M20K"), .intended_device_family("Agilex 5"),
		.lpm_type("altera_syncram")
	) u_ram (.clock0(clk), .clocken0(en), .wren_a(we), .address_a(wa), .data_a(wd), .byteena_a(be), .address_b(ra),
		.rden_b(RE ? re : 1'b1), .q_b(q));
end else begin : g_whole
	altera_syncram #(
		.operation_mode("DUAL_PORT"), .width_a(W), .widthad_a(AW), .numwords_a(D), .width_byteena_a(1),
		.width_b(W), .widthad_b(AW), .numwords_b(D), .address_reg_b("CLOCK0"),
		.outdata_reg_b(OREG ? "CLOCK0" : "UNREGISTERED"), .outdata_aclr_b("NONE"), .outdata_sclr_b("NONE"),
		.rdcontrol_reg_b("CLOCK0"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
		.clock_enable_output_b("BYPASS"), .read_during_write_mode_mixed_ports("OLD_DATA"),
		.power_up_uninitialized("FALSE"), .ram_block_type("M20K"), .intended_device_family("Agilex 5"),
		.lpm_type("altera_syncram")
	) u_ram (.clock0(clk), .clocken0(en), .wren_a(we), .address_a(wa), .data_a(wd), .address_b(ra),
		.rden_b(RE ? re : 1'b1), .q_b(q));
end endgenerate
`else
reg [W-1:0] mem [0:D-1];
reg [W-1:0] lq = {W{1'b0}}, oq = {W{1'b0}};
integer i;
initial for (i = 0; i < D; i = i + 1) mem[i] = {W{1'b0}};
always @(posedge clk) begin
	if (en) begin
		if (we) for (i = 0; i < BYTES; i = i + 1) if (be[i] || BYTES == 1) mem[wa][i*BSIZE +: BSIZE] <= wd[i*BSIZE +: BSIZE];
		if (re || !RE) lq <= mem[ra];
	end
	oq <= lq;
end
assign q = OREG ? oq : lq;
`endif
endmodule


// Written on the clock, read without one: MLABs, in banks of 32 words. A write shows from the next clock.
module aw_a5_mlab #(
	parameter W  = 8,
	parameter AW = 5
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [W-1:0]  wd,
	input  wire [AW-1:0] ra,
	output wire [W-1:0]  q
);
`ifdef ALTERA_RESERVED_QIS
generate if (AW > 5) begin : g_banks
	localparam B = 2**(AW-5);
	wire [W-1:0] bq [0:B-1];
	genvar k;
	for (k = 0; k < B; k = k + 1) begin : g_bank
		aw_a5_mlab #(.W(W), .AW(5)) u_bank (.clk(clk), .we(we && wa[AW-1:5] == k), .wa(wa[4:0]), .wd(wd), .ra(ra[4:0]),
			.q(bq[k]));
	end
	assign q = bq[ra[AW-1:5]];
end else begin : g_one
	// named: only CONSTRAINED_DONT_CARE times the path from a write to its read in the next clock
	altdpram #(
		.width(W), .widthad(AW), .width_byteena(1), .indata_reg("INCLOCK"), .wraddress_reg("INCLOCK"),
		.wrcontrol_reg("INCLOCK"), .rdaddress_reg("UNREGISTERED"), .rdcontrol_reg("UNREGISTERED"),
		.outdata_reg("UNREGISTERED"), .indata_aclr("OFF"), .wraddress_aclr("OFF"), .wrcontrol_aclr("OFF"),
		.rdaddress_aclr("OFF"), .rdcontrol_aclr("OFF"), .outdata_aclr("OFF"), .ram_block_type("MLAB"),
		.read_during_write_mode_mixed_ports("CONSTRAINED_DONT_CARE"), .intended_device_family("Agilex 5"),
		.lpm_type("altdpram")
	) u_mlab (.inclock(clk), .wren(we), .data(wd), .wraddress(wa), .byteena(1'b1), .rdaddress(ra), .q(q));
end endgenerate
`else
reg [W-1:0] mem [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = {W{1'b0}};
always @(posedge clk) if (we) mem[wa] <= wd;
assign q = mem[ra];
`endif
endmodule


// One write and two registered reads of one clock in an M20K's simple quad-port mode: blocks of 2048 x 10 with two reads,
// where simple dual-port needs a copy a read. A read of the word being written gives NO defined value (NOTES, "Quad-port").
module aw_a5_qp #(
	parameter W  = 10,
	parameter AW = 11
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [W-1:0]  wd,
	input  wire          re,
	input  wire [AW-1:0] ra0,
	input  wire [AW-1:0] ra1,
	output wire [W-1:0]  q0,
	output wire [W-1:0]  q1
);
`ifdef ALTERA_RESERVED_QIS
altera_syncram #(
	.operation_mode("QUAD_PORT"), .width_a(W), .widthad_a(AW), .widthad2_a(AW), .numwords_a(2**AW), .width_byteena_a(1),
	.width_b(W), .widthad_b(AW), .widthad2_b(AW), .numwords_b(2**AW), .width_byteena_b(1),
	.address_reg_b("CLOCK0"), .indata_reg_b("CLOCK0"), .rdcontrol_reg_b("CLOCK0"), .wrcontrol_wraddress_reg_b("CLOCK0"),
	.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
	.outdata_sclr_a("NONE"), .outdata_sclr_b("NONE"),
	.clock_enable_input_a("BYPASS"), .clock_enable_input_b("BYPASS"), .clock_enable_output_a("BYPASS"),
	.clock_enable_output_b("BYPASS"), .read_during_write_mode_mixed_ports("DONT_CARE"),
	.read_during_write_mode_port_a("DONT_CARE"), .read_during_write_mode_port_b("DONT_CARE"),
	.power_up_uninitialized("FALSE"), .ram_block_type("M20K"), .intended_device_family("Agilex 5"),
	.lpm_type("altera_syncram")
) u_ram (.clock0(clk), .wren_a(we), .address_a(wa), .data_a(wd), .address2_a(ra0), .rden_a(re), .q_a(q0),
	.wren_b(1'b0), .address_b({AW{1'b1}}), .data_b({W{1'b0}}), .address2_b(ra1), .rden_b(re), .q_b(q1));
`else
reg [W-1:0] mem [0:2**AW-1];
reg [W-1:0] l0 = {W{1'b0}}, l1 = {W{1'b0}};
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = {W{1'b0}};
always @(posedge clk) begin                        // the undefined value: the old word turned over, never a right one
	if (we) mem[wa] <= wd;
	if (re) begin
		l0 <= (we && wa == ra0) ? ~mem[ra0] : mem[ra0];
		l1 <= (we && wa == ra1) ? ~mem[ra1] : mem[ra1];
	end
end
assign q0 = l0, q1 = l1;
`endif
endmodule


// `if (we) m[wa] <= wd; if (re) begin q0 <= m[ra0]; q1 <= m[ra1]; end`, a colliding read the OLD word, on aw_a5_qp:
// the write goes in a clock on, and a read of its word in that clock takes the word from the register, not the RAM.
module aw_a5_1w2r #(
	parameter W  = 10,
	parameter AW = 10
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [W-1:0]  wd,
	input  wire          re,
	input  wire [AW-1:0] ra0,
	input  wire [AW-1:0] ra1,
	output wire [W-1:0]  q0,
	output wire [W-1:0]  q1
);
(* preserve_syn_only *) reg          p_we = 1'b0;
(* preserve_syn_only *) reg [AW-1:0] p_a  = {AW{1'b0}};
reg [W-1:0] p_d = {W{1'b0}}, last = {W{1'b0}};
reg         f0 = 1'b0, f1 = 1'b0;
wire [W-1:0] r0, r1;
always @(posedge clk) begin
	p_we <= we; p_a <= wa; p_d <= wd;
	if (re) begin f0 <= p_we && p_a == ra0; f1 <= p_we && p_a == ra1; last <= p_d; end
end
aw_a5_qp #(.W(W), .AW(AW)) u_qp (.clk(clk), .we(p_we), .wa(p_a), .wd(p_d), .re(re), .ra0(ra0), .ra1(ra1), .q0(r0), .q1(r1));
assign q0 = f0 ? last : r0;
assign q1 = f1 ? last : r1;
endmodule


// One write, two registered reads, never in the same clock: a true dual-port, 1024 x 20 a block. A read's result is
// lost in a clock with `we`: the user reads nothing then.
module aw_a5_tdp2r #(
	parameter W  = 32,
	parameter AW = 10
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [W-1:0]  wd,
	input  wire          re,
	input  wire [AW-1:0] ra0,
	input  wire [AW-1:0] ra1,
	output wire [W-1:0]  q0,
	output wire [W-1:0]  q1
);
// both ports write, port b the odd words: a port that never writes would make Quartus build two copies
wire [AW-1:0] aa = we ? {wa[AW-1:1], 1'b0} : ra0, ab = we ? {wa[AW-1:1], 1'b1} : ra1;
wire          wea = we && !wa[0], web = we && wa[0];
`ifdef ALTERA_RESERVED_QIS
altera_syncram #(
	.operation_mode("BIDIR_DUAL_PORT"), .width_a(W), .widthad_a(AW), .numwords_a(2**AW), .width_byteena_a(1),
	.width_b(W), .widthad_b(AW), .numwords_b(2**AW), .width_byteena_b(1),
	.address_reg_b("CLOCK0"), .indata_reg_b("CLOCK0"), .rdcontrol_reg_b("CLOCK0"), .wrcontrol_wraddress_reg_b("CLOCK0"),
	.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
	.outdata_sclr_a("NONE"), .outdata_sclr_b("NONE"),
	.clock_enable_input_a("BYPASS"), .clock_enable_input_b("BYPASS"), .clock_enable_output_a("BYPASS"),
	.clock_enable_output_b("BYPASS"), .read_during_write_mode_mixed_ports("DONT_CARE"),
	.read_during_write_mode_port_a("DONT_CARE"), .read_during_write_mode_port_b("DONT_CARE"),
	.power_up_uninitialized("FALSE"), .ram_block_type("M20K"), .intended_device_family("Agilex 5"),
	.lpm_type("altera_syncram")
) u_ram (.clock0(clk), .wren_a(wea), .address_a(aa), .data_a(wd), .rden_a(re), .q_a(q0),
	.wren_b(web), .address_b(ab), .data_b(wd), .rden_b(re), .q_b(q1));
`else
reg [W-1:0] mem [0:2**AW-1];
reg [W-1:0] l0 = {W{1'b0}}, l1 = {W{1'b0}};
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = {W{1'b0}};
always @(posedge clk) begin
	if (wea) mem[aa] <= wd;
	if (web) mem[ab] <= wd;
	if (re) begin l0 <= we ? ~mem[aa] : mem[aa]; l1 <= we ? ~mem[ab] : mem[ab]; end     // (undefined beside a write)
end
assign q0 = l0, q1 = l1;
`endif
endmodule

`default_nettype wire
