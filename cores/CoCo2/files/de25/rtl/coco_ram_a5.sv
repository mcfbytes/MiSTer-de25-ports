// SPDX-License-Identifier: GPL-3.0-or-later
// The CoCo2 core's Verilog RAMs on the DE25-Nano (de25/NOTES.md, "Block RAM"). The VHDL ones are in coco_ram_a5.vhd.

// Cassette_Write.sv's sector buffer: upstream's module name and ports around the framework's a5_tdp.
// As upstream, a port that writes reads its own new data.
module cass_dpram
(
	input        clock,

	input  [8:0] address_a,
	input  [7:0] data_a,
	input        wren_a,
	output [7:0] q_a,

	input  [8:0] address_b,
	input  [7:0] data_b,
	input        wren_b,
	output [7:0] q_b
);

a5_tdp #(.ABITS(9), .BYTES(1), .BSIZE(8)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

// 2 KB with contents, one write port and one read port, for the cassette overlay. FILE is a $readmemh file of 2048
// bytes named from the project root. A read of the byte being written gives the old one, as cas_dpram's text says.
module coco_hexram_a5 #(parameter FILE = "")
(
	input             clock,
	input             wren,
	input      [10:0] wraddress,
	input       [7:0] data,
	input      [10:0] rdaddress,
	output reg  [7:0] q
);

(* ramstyle = "M20K" *) reg [7:0] mem[0:2047];
initial $readmemh(FILE, mem);

always @(posedge clock) begin
	if (wren) mem[wraddress] <= data;
	q <= mem[rdaddress];
end

endmodule
