// SPDX-License-Identifier: GPL-3.0-or-later
// ieeedrv_rom and ieeedrv_mem of rtl/ieee_drive/ieee_misc.sv for this device. Their outputs are registered: data comes
// TWO clocks after the address. ieee_rommux counts on it (OFFSET 3): one clock would hand each drive the other's byte.
`default_nettype none

// read at port A, loaded at port B. data_a, wren_a and q_b are open in every instance and do nothing here
module ieeedrv_rom #(
	parameter DATAWIDTH = 8,
	parameter ADDRWIDTH = 8,
	parameter NUMWORDS  = 2**ADDRWIDTH,
	parameter INITFILE  = "UNUSED"
) (
	input  wire                 clock_a,
	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output reg  [DATAWIDTH-1:0] q_a,

	input  wire                 clock_b,
	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	output wire [DATAWIDTH-1:0] q_b
);

generate
	if (NUMWORDS != 2**ADDRWIDTH) begin : bad_size
		initial $error("ieeedrv_rom: %0d words do not fill the address range", NUMWORDS);
	end
endgenerate

wire [DATAWIDTH-1:0] q;
assign q_b = {DATAWIDTH{1'b0}};
always @(posedge clock_a) q_a <= q;

a5_dpram_difclk #(.addr_width_a(ADDRWIDTH), .data_width_a(DATAWIDTH), .addr_width_b(ADDRWIDTH),
	.data_width_b(DATAWIDTH), .mem_init_file(INITFILE)) ram (
	.clock0(clock_b), .address_a(address_b), .data_a(data_b), .enable_a(1'b1), .wren_a(wren_b), .q_a(), .cs_a(1'b1),
	.clock1(clock_a), .address_b(address_a), .data_b({DATAWIDTH{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(1'b1)
);

endmodule


// both ports write. The two clocks are one net in this core (ieeedrv_logic.sv, ieeedrv_trkgen.sv): clock_a clocks both
module ieeedrv_mem #(
	parameter DATAWIDTH = 8,
	parameter ADDRWIDTH = 8
) (
	input  wire                 clock_a,
	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output reg  [DATAWIDTH-1:0] q_a,

	input  wire                 clock_b,
	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	output reg  [DATAWIDTH-1:0] q_b
);

wire [DATAWIDTH-1:0] qa, qb;
always @(posedge clock_a) begin
	q_a <= qa;
	q_b <= qb;
end

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(qa),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(qb)
);

endmodule

`default_nettype wire
