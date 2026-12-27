// SPDX-License-Identifier: GPL-3.0-or-later
// One MLAB of up to 32 words: written on the clock, read without one. A module of its own, because Quartus Prime Pro
// builds an array declared inside a generate loop of registers (de25/NOTES.md, "Memories").
module a5_mlab #(
	parameter W  = 8,
	parameter AW = 5
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [W-1:0]  d,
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
always @(posedge clk) if (we) mlab_mem[wa] <= d;
assign q = mlab_mem[ra];
`endif

endmodule
