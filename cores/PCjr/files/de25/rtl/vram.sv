// SPDX-License-Identifier: GPL-3.0-or-later
// `vram` for the DE25-Nano: rtl/video/vram.v's module, names and ports, over the framework's RAMs (ram_a5.sv). The CPU
// reads and writes on clka and the picture is read on clkb, which no one M20K can do: two copies, written together.
//
// Upstream's enables hold the outputs: here a register beside each RAM does it. Port B only reads (its one user ties
// web to 0). No contents: the core writes the picture itself (de25/NOTES.md).

`default_nettype none

module vram #(
	parameter AW = 16
) (
	input  wire          clka,
	input  wire          ena,
	input  wire          wea,
	input  wire [AW-1:0] addra,
	input  wire [7:0]    dina,
	output wire [7:0]    douta,
	input  wire          clkb,
	input  wire          enb,
	input  wire          web,       // not connected: see above
	input  wire [AW-1:0] addrb,
	input  wire [7:0]    dinb,      // not connected
	output wire [7:0]    doutb
);

wire       we = ena & wea;
wire [7:0] qa, qb;

// the CPU's copy
a5_spram_sz #(.addr_width(AW), .data_width(8)) cpu_ram (
	.clock(clka), .address(addra), .data(dina), .enable(1'b1), .wren(we), .q(qa), .cs(1'b1)
);

// the picture's copy
a5_dpram_difclk #(.addr_width_a(AW), .data_width_a(8), .addr_width_b(AW), .data_width_b(8)) video_ram (
	.clock0(clka), .address_a(addra), .data_a(dina), .enable_a(1'b1), .wren_a(we), .q_a(), .cs_a(1'b1),
	.clock1(clkb), .address_b(addrb), .data_b(8'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(qb), .cs_b(1'b1)
);

// the RAM's output is good on the clock after a read; from then on the register has it, through writes and idle clocks
reg       ra = 1'b0, rb = 1'b0;
reg [7:0] ha = 8'd0, hb = 8'd0;
assign douta = ra ? qa : ha;
assign doutb = rb ? qb : hb;
always @(posedge clka) begin
	ra <= ena & ~wea;
	ha <= douta;
end
always @(posedge clkb) begin
	rb <= enb;
	hb <= doutb;
end

endmodule

`default_nettype wire
