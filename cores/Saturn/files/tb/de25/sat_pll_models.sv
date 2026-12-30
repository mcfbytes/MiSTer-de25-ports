// SPDX-License-Identifier: GPL-3.0-or-later
// Models of the Saturn core's four IOPLLs and of the clock network's buffer, for its benches.
`timescale 1ps/1ps

module sat_pll_model #(parameter real T = 8791.2, parameter real P = 6000.0, parameter integer LOCK = 3000000)
(
	input      rst,
	output reg o_sys = 1'b0, o_ram = 1'b0,
	output wire o_sdr,
	output reg locked = 1'b0
);
reg ph = 1'b0;
always begin
	#(T / 2.0);
	if (rst) begin o_ram = 1'b0; o_sys = 1'b0; ph = 1'b0; end
	else begin
		o_ram = ~o_ram;
		if (o_ram) begin ph = ~ph; if (ph) o_sys = 1'b1; else o_sys = 1'b0; end
	end
end
reg s = 1'b0;
always @(o_ram) s <= #(P) o_ram;
assign o_sdr = s;
always begin
	wait (!rst); #(LOCK); if (!rst) locked = 1'b1;
	wait (rst); locked = 1'b0;
end
endmodule

module de25_pll_core(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, outclk_3, locked);
sat_pll_model #(.T(8791.209)) m(.rst(rst), .o_sys(outclk_0), .o_ram(outclk_1), .o_sdr(outclk_2), .locked(locked));
assign outclk_3 = outclk_1;
endmodule
module de25_pll_vid(input wire refclk, rst, permit_cal, output wire outclk_0, outclk_1, outclk_2, locked);
sat_pll_model #(.T(9367.681)) m(.rst(rst | ~permit_cal), .o_sys(outclk_0), .o_ram(outclk_1), .o_sdr(outclk_2), .locked(locked));
endmodule
module de25_pll_vid_alt(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, locked);
sat_pll_model #(.T(9302.326)) m(.rst(rst), .o_sys(outclk_0), .o_ram(outclk_1), .o_sdr(outclk_2), .locked(locked));
endmodule
module de25_pll_vid_alt2(input wire refclk, rst, output wire outclk_0, outclk_1, locked);
wire nc;
sat_pll_model #(.T(8730.159)) m(.rst(rst), .o_sys(outclk_0), .o_ram(outclk_1), .o_sdr(nc), .locked(locked));
endmodule
module GLOBAL(input wire in, output wire out);
assign out = in;
endmodule
