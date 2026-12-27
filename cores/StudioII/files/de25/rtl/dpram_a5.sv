// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  dpram_a5.sv -- rtl/dpram.sv's module for the Agilex 5
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

// Every instance ties port B off, so this is one inferred M20K port; q_a during a write is not used by the core
// (de25/NOTES.md, "Memories").
module dpram #(
	parameter data_width_g = 8,
	parameter addr_width_g = 14,
	parameter init_file_g = ""
) (
	input  wire                     clock,

	input  wire                     ram_cs,
	input  wire                     wren_a,
	input  wire  [addr_width_g-1:0] address_a,
	input  wire  [data_width_g-1:0] data_a,
	output logic [data_width_g-1:0] q_a,

	// not built: writes are ignored and q_b is 0
	input  wire                     ram_cs_b,
	input  wire                     wren_b,
	input  wire  [addr_width_g-1:0] address_b,
	input  wire  [data_width_g-1:0] data_b,
	output wire  [data_width_g-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [data_width_g-1:0] mem [0:(2**addr_width_g)-1];

generate
	if (init_file_g != "") begin : init_rom
		initial $readmemh(init_file_g, mem);
	end else begin : init_zero
		initial begin : fill
			integer i;
			for (i = 0; i < 2**addr_width_g; i = i + 1) mem[i] = '0;
		end
	end
endgenerate

always @(posedge clock) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end

assign q_b = '0;

endmodule
