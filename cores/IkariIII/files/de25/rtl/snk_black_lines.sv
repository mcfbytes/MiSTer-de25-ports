// SPDX-License-Identifier: GPL-3.0-or-later
// "CRT 100%": every second line of the doubled picture is black. On the DE10 a case of upstream's own sys/scanlines.v; VGA_SL has no
// room for it in the framework. The line flag works as there; like there, not while the picture comes from the frame buffer.
`default_nettype none
module snk_black_lines(input wire clk, on, hs, vs, input wire [23:0] din, output wire [23:0] dout);
	reg old_hs = 0, old_vs = 0, dark = 0;
	always @(posedge clk) begin
		old_hs <= hs;
		old_vs <= vs;
		if (old_hs && !hs) dark <= dark ^ on;
		if (old_vs && !vs) dark <= 0;
	end
	assign dout = dark ? 24'd0 : din;
endmodule
`default_nettype wire
