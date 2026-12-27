// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for what the core's elaboration and simulation have no Verilog source for: the core's IOPLL
// (de25/core_up) and the VHDL entity eReg_SavestateV (rtl/bus_savestates.vhd), whose generics gb.v and others set.
`timescale 1ps/1ps

module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire locked);
`ifdef GB_SIM
// clk_ram, clk_sys = clk_ram / 2 with its rising edges on clk_ram's, and clk_ram 11000 ps late
reg c0 = 0, c1 = 0, c2 = 0, l = 0;
assign {outclk_0, outclk_1, outclk_2, locked} = {c0, c1, c2, l};
initial begin #300000; l = 1; end
initial begin #20; forever begin c0 = 1; c1 = ~c1; #7450; c0 = 0; #7450; end end
initial begin #11020; forever begin c2 = 1; #7450; c2 = 0; #7450; end end
`else
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign locked   = ~rst & permit_cal;
`endif
endmodule

module eReg_SavestateV #(parameter index = 0, Adr = 0, upper = 0, lower = 0, parameter [63:0] def = 0) (input wire clk,
	input wire [63:0] BUS_Din, input wire [9:0] BUS_Adr, input wire BUS_wren, input wire BUS_rst, output reg [63:0] BUS_Dout,
	input wire [upper:lower] Din, output reg [upper:lower] Dout);
initial Dout = def[upper:lower];
always @(posedge clk) if (BUS_rst) Dout <= def[upper:lower]; else if (BUS_Adr == 10'(Adr + index) && BUS_wren) Dout <= BUS_Din[upper:lower];
always @* begin BUS_Dout = 64'd0; if (BUS_Adr == 10'(Adr + index)) BUS_Dout[upper:lower] = Din; end
endmodule
