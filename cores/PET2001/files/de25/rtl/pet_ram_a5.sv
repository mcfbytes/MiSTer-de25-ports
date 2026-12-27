// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/bram.vhd's dpram for this device, on the framework's M20K forms (de25/rtl/ram_a5.sv). One clock; read data comes
// one clock after the address, and a port reads back what it writes. The unused cs_* and enable_* inputs are gone.
`default_nettype none

module dpram #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = " "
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

generate
if (mem_init_file == " ") begin : plain
	a5_tdp #(.ABITS(addr_width), .BYTES(1), .BSIZE(data_width)) ram (
		.clock(clock),
		.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
		.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
	);
end else begin : init
	// Two ports with contents have no M20K form: two copies, both written from port A, each read by one port.
	// Port B cannot write here, and q_a is undefined on the clock after a write (de25/NOTES.md, "Memories").
	a5_dpram_difclk #(.addr_width_a(addr_width), .data_width_a(data_width), .addr_width_b(addr_width),
		.data_width_b(data_width), .mem_init_file(mem_init_file)) copy_a (
		.clock0(clock), .address_a(address_a), .data_a(data_a), .enable_a(1'b1), .wren_a(wren_a), .q_a(), .cs_a(1'b1),
		.clock1(clock), .address_b(address_a), .data_b({data_width{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q_a), .cs_b(1'b1)
	);
	a5_dpram_difclk #(.addr_width_a(addr_width), .data_width_a(data_width), .addr_width_b(addr_width),
		.data_width_b(data_width), .mem_init_file(mem_init_file)) copy_b (
		.clock0(clock), .address_a(address_a), .data_a(data_a), .enable_a(1'b1), .wren_a(wren_a), .q_a(), .cs_a(1'b1),
		.clock1(clock), .address_b(address_b), .data_b({data_width{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q_b), .cs_b(1'b1)
	);
end
endgenerate

endmodule

`default_nettype wire
