// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sat_ram_a5.sv -- the Saturn core's RAM primitives on the DE25-Nano (Agilex 5)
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

// The core names altsyncram, altdpram and scfifo in place and sets them with defparam. Under MISTER_DE25 it names these
// instead: the same ports and parameters, in the forms Quartus Prime Pro builds (de25/NOTES.md, "Block RAM").

// altsyncram: SINGLE_PORT, ROM, DUAL_PORT (port B on clock0 or clock1) and BIDIR_DUAL_PORT, outputs unregistered.
module sat_syncram #(
	parameter operation_mode                     = "BIDIR_DUAL_PORT",
	parameter width_a                            = 1,
	parameter widthad_a                          = 1,
	parameter numwords_a                         = 0,
	parameter width_b                            = 1,
	parameter widthad_b                          = 1,
	parameter numwords_b                         = 0,
	parameter width_byteena_a                    = 1,
	parameter width_byteena_b                    = 1,
	parameter byte_size                          = 8,
	parameter address_reg_b                      = "CLOCK1",
	parameter init_file                          = " ",
	parameter outdata_reg_a                      = "UNREGISTERED",
	parameter outdata_reg_b                      = "UNREGISTERED",
	// set by the core, without effect here
	parameter address_aclr_a                     = "NONE",
	parameter address_aclr_b                     = "NONE",
	parameter byteena_reg_b                      = "CLOCK0",
	parameter clock_enable_input_a               = "BYPASS",
	parameter clock_enable_input_b               = "BYPASS",
	parameter clock_enable_output_a              = "BYPASS",
	parameter clock_enable_output_b              = "BYPASS",
	parameter indata_reg_b                       = "CLOCK0",
	parameter intended_device_family             = "",
	parameter lpm_hint                           = "",
	parameter lpm_type                           = "",
	parameter outdata_aclr_a                     = "NONE",
	parameter outdata_aclr_b                     = "NONE",
	parameter power_up_uninitialized             = "FALSE",
	parameter ram_block_type                     = "AUTO",
	parameter read_during_write_mode_mixed_ports = "DONT_CARE",
	parameter read_during_write_mode_port_a      = "DONT_CARE",
	parameter read_during_write_mode_port_b      = "DONT_CARE",
	parameter wrcontrol_wraddress_reg_b          = "CLOCK0"
) (
	input  wire                       clock0,
	input  wire                       clock1,
	input  wire [widthad_a-1:0]       address_a,
	input  wire [width_a-1:0]         data_a,
	input  wire                       wren_a,
	input  wire [width_byteena_a-1:0] byteena_a,
	output wire [width_a-1:0]         q_a,
	input  wire [widthad_b-1:0]       address_b,
	input  wire [width_b-1:0]         data_b,
	input  wire                       wren_b,
	input  wire [width_byteena_b-1:0] byteena_b,
	output wire [width_b-1:0]         q_b,
	// tied by the core, without effect here
	input  wire                       aclr0, aclr1, addressstall_a, addressstall_b,
	input  wire                       clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
	output wire [2:0]                 eccstatus
);

localparam INIT  = (init_file != " ") && (init_file != "") && (init_file != "UNUSED");
localparam BYTES = width_byteena_a;
localparam BSIZE = width_a / BYTES;
wire rclk;

assign eccstatus = 3'd0;

generate
if (outdata_reg_a != "UNREGISTERED" || outdata_reg_b != "UNREGISTERED") begin : g_bad_oreg
	sat_syncram_registered_output_not_supported bad();
end
if (address_reg_b == "CLOCK0") begin : g_c0
	assign rclk = clock0;
end else begin : g_c1
	assign rclk = clock1;
end

if (operation_mode == "ROM") begin : g_rom
	assign q_b = {width_b{1'b0}};
	altera_syncram #(
		.operation_mode("ROM"), .width_a(width_a), .widthad_a(widthad_a), .numwords_a(numwords_a),
		.width_byteena_a(1), .outdata_reg_a("UNREGISTERED"), .outdata_aclr_a("NONE"), .init_file(init_file),
		.clock_enable_input_a("BYPASS"), .clock_enable_output_a("BYPASS"), .ram_block_type("M20K"),
		.intended_device_family("Agilex 5"), .lpm_type("altera_syncram")
	) ram (.clock0(clock0), .address_a(address_a), .q_a(q_a));
end

else if (operation_mode == "SINGLE_PORT") begin : g_sp
	assign q_b = {width_b{1'b0}};
	if (INIT || BYTES != 1) begin : g_bad
		sat_syncram_single_port_form_not_supported bad();
	end
	(* ramstyle = "M20K, no_rw_check" *) reg [width_a-1:0] sp_mem [0:2**widthad_a-1];
	reg [width_a-1:0] sp_q = {width_a{1'b0}};
	integer i;
	initial for (i = 0; i < 2**widthad_a; i = i + 1) sp_mem[i] = {width_a{1'b0}};
	// a write reads its own new data
	always @(posedge clock0)
		if (wren_a) begin sp_mem[address_a] <= data_a; sp_q <= data_a; end
		else sp_q <= sp_mem[address_a];
	assign q_a = sp_q;
end

else if (operation_mode == "DUAL_PORT") begin : g_dp
	assign q_a = {width_a{1'b0}};
	if (width_a != width_b || widthad_a != widthad_b) begin : g_bad
		sat_syncram_mixed_width_not_supported bad();
	end
	if (INIT) begin : g_init
		altera_syncram #(
			.operation_mode("DUAL_PORT"), .width_a(width_a), .widthad_a(widthad_a), .numwords_a(numwords_a),
			.width_b(width_b), .widthad_b(widthad_b), .numwords_b(numwords_b), .width_byteena_a(BYTES),
			.byte_size(byte_size), .address_reg_b("CLOCK0"), .outdata_reg_b("UNREGISTERED"), .outdata_aclr_b("NONE"),
			.clock_enable_input_a("BYPASS"), .clock_enable_input_b("BYPASS"), .clock_enable_output_b("BYPASS"),
			.read_during_write_mode_mixed_ports("DONT_CARE"), .power_up_uninitialized("FALSE"),
			.init_file(init_file), .ram_block_type("M20K"), .intended_device_family("Agilex 5"),
			.lpm_type("altera_syncram")
		) ram (.clock0(clock0), .address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(byteena_a),
			.address_b(address_b), .q_b(q_b));
	end else begin : g_inf
		sat_a5_sdp #(.AW(widthad_a), .BYTES(BYTES), .BSIZE(BSIZE)) ram (
			.wclk(clock0), .we(wren_a), .be(byteena_a), .waddr(address_a), .wdata(data_a),
			.rclk(rclk), .raddr(address_b), .q(q_b));
	end
end

else if (operation_mode == "BIDIR_DUAL_PORT") begin : g_tdp
	if (INIT || address_reg_b != "CLOCK0" || width_a != width_b || widthad_a != widthad_b ||
	    width_byteena_a != width_byteena_b) begin : g_bad
		sat_syncram_true_dual_port_form_not_supported bad();
	end
	// one memory a byte: a byte-enabled true dual-port RAM is not inferred (Info 276007)
	genvar k;
	for (k = 0; k < BYTES; k = k + 1) begin : g_lane
		a5_tdp #(.ABITS(widthad_a), .BYTES(1), .BSIZE(BSIZE)) ram (
			.clock(clock0),
			.address_a(address_a), .data_a(data_a[k*BSIZE +: BSIZE]), .wren_a(wren_a & byteena_a[k]), .byteena_a(1'b1),
			.q_a(q_a[k*BSIZE +: BSIZE]),
			.address_b(address_b), .data_b(data_b[k*BSIZE +: BSIZE]), .wren_b(wren_b & byteena_b[k]), .byteena_b(1'b1),
			.q_b(q_b[k*BSIZE +: BSIZE]));
	end
end

else begin : g_bad_mode
	sat_syncram_operation_mode_not_supported bad();
end
endgenerate

endmodule


// Simple dual-port, one width, byte enables, the read address registered on rclk: in block RAM, as upstream's are. The
// logic is what runs out on this chip, not the M20K (de25/NOTES.md, "Making it smaller"); MLAB = 1 is the other form.
module sat_a5_sdp #(
	parameter AW    = 8,
	parameter BYTES = 1,
	parameter BSIZE = 8,
	parameter MLAB  = 0
) (
	input  wire                   wclk,
	input  wire                   we,
	input  wire [BYTES-1:0]       be,
	input  wire [AW-1:0]          waddr,
	input  wire [BYTES*BSIZE-1:0] wdata,
	input  wire                   rclk,
	input  wire [AW-1:0]          raddr,
	output reg  [BYTES*BSIZE-1:0] q
);

integer i;
initial q = {(BYTES*BSIZE){1'b0}};

generate
if (MLAB) begin : g_mlab
	(* ramstyle = "MLAB, no_rw_check" *) reg [BYTES-1:0][BSIZE-1:0] ml_mem [0:2**AW-1];
	initial for (i = 0; i < 2**AW; i = i + 1) ml_mem[i] = {(BYTES*BSIZE){1'b0}};
	always @(posedge wclk) if (we)
		for (i = 0; i < BYTES; i = i + 1) if (be[i]) ml_mem[waddr][i] <= wdata[i*BSIZE +: BSIZE];
	always @(posedge rclk) q <= ml_mem[raddr];
end else begin : g_m20k
	(* ramstyle = "M20K, no_rw_check" *) reg [BYTES-1:0][BSIZE-1:0] m2_mem [0:2**AW-1];
	initial for (i = 0; i < 2**AW; i = i + 1) m2_mem[i] = {(BYTES*BSIZE){1'b0}};
	always @(posedge wclk) if (we)
		for (i = 0; i < BYTES; i = i + 1) if (be[i]) m2_mem[waddr][i] <= wdata[i*BSIZE +: BSIZE];
	always @(posedge rclk) q <= m2_mem[raddr];
end
endgenerate

endmodule


// altdpram as the core uses it: an MLAB written on inclock and read without a clock; one memory a byte enable.
module sat_dpram #(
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

genvar k;
generate
if (outdata_reg != "UNREGISTERED" || rdaddress_reg != "UNREGISTERED") begin : g_bad
	sat_dpram_registered_read_not_supported bad();
end
for (k = 0; k < width_byteena; k = k + 1) begin : g_lane
	wire we = wren & byteena[k];
	if (widthad > 6) begin : g_bad_depth
		sat_dpram_depth_not_supported bad();
	end else if (widthad == 6) begin : g_two
		wire [BW-1:0] q0, q1;
		sat_a5_mlab #(.W(BW), .AW(5)) lo (.clk(inclock), .we(we & ~wraddress[widthad-1]), .d(data[k*BW +: BW]),
			.wa(wraddress[4:0]), .ra(rdaddress[4:0]), .q(q0));
		sat_a5_mlab #(.W(BW), .AW(5)) hi (.clk(inclock), .we(we & wraddress[widthad-1]), .d(data[k*BW +: BW]),
			.wa(wraddress[4:0]), .ra(rdaddress[4:0]), .q(q1));
		assign q[k*BW +: BW] = rdaddress[widthad-1] ? q1 : q0;
	end else begin : g_one
		sat_a5_mlab #(.W(BW), .AW(widthad)) ram (.clk(inclock), .we(we), .d(data[k*BW +: BW]), .wa(wraddress), .ra(rdaddress),
			.q(q[k*BW +: BW]));
	end
end
endgenerate

endmodule


// One MLAB row of up to 32 words: written on the clock, read without one, 0 at power-up. Quartus Prime Pro builds an array
// inside a for-generate of registers (de25/NOTES.md, "Making it smaller").
module sat_a5_mlab #(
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


// The SH-2 cache's LRU and valid bits, 64 lines of 10 bits: written on the clock, read without one.
module SatLineRam (
	input  wire       clock,
	input  wire [9:0] data,
	input  wire [5:0] rdaddress, wraddress,
	input  wire       wren,
	output wire [9:0] q
);
sat_dpram #(.width(10), .widthad(6), .width_byteena(1)) ram (.inclock(clock), .data(data), .wraddress(wraddress), .wren(wren),
	.byteena(1'b1), .rdaddress(rdaddress), .q(q), .outclock(1'b0), .aclr(1'b0), .inclocken(1'b1), .outclocken(1'b1),
	.rdaddressstall(1'b0), .wraddressstall(1'b0), .rden(1'b1));
endmodule


// scfifo as the CD data path uses it: one clock, show-ahead, no overflow or underflow check. A word written into an
// empty FIFO shows two clocks later, as scfifo's does.
module sat_scfifo #(
	parameter lpm_width               = 8,
	parameter lpm_numwords            = 64,
	parameter lpm_widthu              = 6,
	parameter lpm_showahead           = "ON",
	// set by the core, without effect here
	parameter add_ram_output_register = "OFF",
	parameter intended_device_family  = "",
	parameter lpm_hint                = "",
	parameter lpm_type                = "",
	parameter overflow_checking       = "OFF",
	parameter underflow_checking      = "OFF",
	parameter use_eab                 = "ON"
) (
	input  wire                  clock,
	input  wire [lpm_width-1:0]  data,
	input  wire                  rdreq,
	input  wire                  wrreq,
	output wire                  empty,
	output wire                  full,
	output wire [lpm_width-1:0]  q,
	// unconnected in the core, without effect here
	input  wire                  aclr, sclr,
	output wire                  almost_empty, almost_full,
	output wire [1:0]            eccstatus,
	output wire [lpm_widthu-1:0] usedw
);

generate
if (lpm_showahead != "ON" || lpm_numwords != 2**lpm_widthu) begin : g_bad
	sat_scfifo_form_not_supported bad();
end
endgenerate

(* ramstyle = "MLAB, no_rw_check" *) reg [lpm_width-1:0] fifo_mem [0:lpm_numwords-1];
reg [lpm_widthu-1:0] wp = 0, rp = 0;
reg   [lpm_widthu:0] n = 0;             // words written
reg   [lpm_widthu:0] vis = 0;           // words the reader may see, one clock behind a write
reg                  wr_q = 1'b0;

always @(posedge clock) begin
	wr_q <= wrreq;
	if (wrreq) begin fifo_mem[wp] <= data; wp <= wp + 1'd1; end
	if (rdreq) rp <= rp + 1'd1;
	n   <= n + {{lpm_widthu{1'b0}}, wrreq} - {{lpm_widthu{1'b0}}, rdreq};
	vis <= vis + {{lpm_widthu{1'b0}}, wr_q} - {{lpm_widthu{1'b0}}, rdreq};
end

assign q            = fifo_mem[rp];
assign empty        = vis == 0;
assign full         = n[lpm_widthu];
assign usedw        = n[lpm_widthu-1:0];
assign almost_empty = 1'b0;
assign almost_full  = 1'b0;
assign eccstatus    = 2'd0;

endmodule

`default_nettype wire
