// SPDX-License-Identifier: GPL-3.0-or-later
// The benches' clocks at the rates of de25/core_mhz, vid_mhz and vid_alt_mhz, all from one start: 5, 12 or 14 clocks in 125 ns
`timescale 1ps/1ps
module nmk16_clk #(parameter integer N = 5, P = 0)(output reg o);
longint i = 0;
initial begin o = 0; #(P); forever begin i++; #((i * 125000) / (2 * N) - ((i - 1) * 125000) / (2 * N)); o = !o; end end
endmodule
module nmk16_lock(input wire rst, output reg locked);
initial begin locked = 0; #1 wait (!rst); #2000000 locked = 1; end
endmodule
// a clock let out from the second edge of `en` on, whole pulses only (de25_clkgate behind de25/rtl/pll_video*.sv)
module nmk16_rel(input wire clk, input wire en, output wire o);
reg [1:0] rel = 0; reg l = 0; always @(posedge en) rel <= {rel[0], 1'b1};
always @(*) if (!clk) l = rel[1]; assign o = clk & l;
endmodule
`ifdef MISTER_DE25
module de25_clkgate(input wire inclk, input wire ena, output wire outclk);
reg l = 0; always @(*) if (!inclk) l = ena; assign outclk = inclk & l;
endmodule
// an IOPLL at an HVIO site: without a reference in the first microsecond after configuration it never runs (docs/DE25_PLL.md 2.2)
module nmk16_hvio(input wire refclk, input wire clk, output wire o);
reg [3:0] n = 0; reg ok = 0; always @(posedge refclk) if (n != 15) n <= n + 1;
initial begin #1000000 ok = n == 15; if (!ok) $display("FAIL the video PLL at an HVIO site has no reference at user mode: it does not lock"); end assign o = clk & ok;
endmodule
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
nmk16_clk #(5) a(outclk_0); nmk16_clk #(12) b(outclk_1); nmk16_clk #(12, 7292) c(outclk_2); nmk16_lock l(rst, locked);
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
wire c; nmk16_clk #(12) a(c); nmk16_hvio h(refclk, c, outclk_0); nmk16_lock l(rst, locked);
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
wire c; nmk16_clk #(14) a(c); nmk16_hvio h(refclk, c, outclk_0); nmk16_lock l(rst, locked);
endmodule
`else
// the DE10's PLLs, and its lock as late as the DE25's two flops make it
module nmk16_lock2(input wire refclk, input wire rst, output reg locked, input wire clk);
reg [3:0] por = 4'hF; reg s = 0; wire l;
always @(posedge refclk) if (por != 0) por <= por - 4'd1;
nmk16_lock m(rst | (por != 0), l);
initial locked = 0;
always @(posedge clk) {locked, s} <= {s, l};
endmodule
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
nmk16_clk #(5) a(outclk_0); nmk16_clk #(12) b(outclk_1); nmk16_lock2 l(refclk, rst, locked, outclk_0);
endmodule
module pll_video96(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
wire c; nmk16_clk #(12) a(c); nmk16_rel g(c, refclk, outclk_0); assign locked = 1'b1;
endmodule
module pll_video112(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
wire c; nmk16_clk #(14) a(c); nmk16_rel g(c, refclk, outclk_0); assign locked = 1'b1;
endmodule
module altddio_out #(parameter width = 1, extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "", power_up_high = "")
	(input wire datain_h, input wire datain_l, input wire outclock, output wire dataout, input wire aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
