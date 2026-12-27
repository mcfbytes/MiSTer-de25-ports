// SPDX-License-Identifier: GPL-3.0-or-later
// Apple-II.sv's pixel enable (tb/de25/apple2_bench.sh cepix): from every start phase, gamma_corr's capture edge, which is the
// CLK_VIDEO edge that first sees ce_pix high, must be an edge of clk_sys, one in 4 CLK_VIDEO clocks or one in 8.
`timescale 1ns/1ps
module apple2_cepix_tb;
reg vid = 0, sys = 0; reg [127:0] status = 0;
integer t = 0, p, d, m, k, bad = 0, seen;
wire ce;
cepix dut(.clk_sys(sys), .CLK_VIDEO(vid), .status(status), .ce_pix(ce));
initial begin
	for (m = 0; m < 2; m = m + 1) for (p = 0; p < 4; p = p + 1) for (d = 0; d < 8; d = d + 1) begin
		status = 0; status[16] = m; dut.div = d; t = p; seen = 0;
		for (k = 0; k < 160; k = k + 1) step(k);   // one CLK_VIDEO clock; clk_sys rises with it when t is 0
		if (seen != (m ? 16 : 32)) begin bad = bad + 1; $display("FAIL div/%0d phase %0d start %0d: %0d pixels", m ? 8 : 4, p, d, seen); end
	end
	if (bad == 0) $display("PASS 64 start phases");
	$finish;
end
reg prev = 0;
task step(input integer n);
	begin
		// the values just before the edge decide the capture
		if (n >= 32 && ce && !prev) begin
			seen = seen + 1;
			if (t != 0) begin bad = bad + 1; if (bad < 5) $display("FAIL a pixel is taken %0d CLK_VIDEO clocks after clk_sys's edge", t); end
		end
		prev = ce;
		if (t == 0) begin vid = 1; sys = 1; end else begin vid = 1; if (t == 2) sys = 0; end
		#8 vid = 0; #8;
		t = (t + 1) % 4;
	end
endtask
endmodule
