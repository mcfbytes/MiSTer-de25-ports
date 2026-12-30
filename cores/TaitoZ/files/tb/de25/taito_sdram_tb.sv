// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/*_sdram.sh: rtl/sdram.sv in its DE25 form on two strict chips, and its DE10 text on two lenient ones.
// Both take random requests on all four channels; every word read is compared, and each read's ACTIVE to ack in clocks.
`timescale 1ps/1ps
`ifndef CH1W
`define CH1W 32
`endif
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="",
	power_up_high="", width=1) (input datain_h, datain_l, outclock, output dataout, input aclr, aset, oe, outclocken, sclr, sset);
	assign dataout = outclock ? datain_h : datain_l;
endmodule

// one controller with its two chips and the four requesters; D=1 is the DE25 form
`define PAD25 SDRAM_CLK(sck), .clk_pad(clk_pad)
`define SIDE(NAME, MOD, XSTRICT, XDI, CO, PADPORT) \
module NAME #(parameter integer N = 2000, SEED = 1, PH = 6533, R = 0, SKEW = 0, DC = 0) (input wire clk, input wire clk_pad, input wire init, output reg done); \
	wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire cs, we, ras, cas, cke, sck, ml, mh; \
	reg doRefresh = 0; \
	reg [26:0] ad1 = 0, ad2 = 0, ad3 = 0, ad4 = 0; reg rq1 = 0, rq2 = 0, rq3 = 0, rq4 = 0; reg rnw = 1; reg [15:0] din = 0; reg [1:0] be = 0; \
	wire ak1, ak2, ak3, ak4; wire [`CH1W-1:0] q1; wire [15:0] q2; wire [63:0] q3, q4; \
	MOD dut(.init(init), .clk(clk), .doRefresh(doRefresh), .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(ba), \
		.SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CKE(cke), .PADPORT, \
		.ch1_addr(ad1), .ch1_dout(q1), .ch1_req(rq1), .ch1_ack(ak1), .ch2_addr(ad2), .ch2_dout(q2), .ch2_req(rq2), .ch2_ack(ak2), \
		.ch3_addr(ad3), .ch3_dout(q3), .ch3_din(din), .ch3_be(be), .ch3_req(rq3), .ch3_rnw(rnw), .ch3_ack(ak3), \
		.ch4_addr(ad4), .ch4_dout(q4), .ch4_req(rq4), .ch4_ack(ak4)); \
	wire [15:0] do0, do1; wire oe0, oe1; \
	wire [20:0] pins; wire [15:0] dqc; wire drv; \
	assign #(SKEW) pins = {cs, ras, cas, we, ba, a, mh, ml}; \
	assign #(SKEW) dqc = dq; \
	assign #(SKEW) drv = dut.drive_now; \
	assign dq = oe0 ? do0 : oe1 ? do1 : 16'hzzzz; \
	wire sckc; assign #(DC) sckc = sck; \
	taito_sdram_model #(.STRICT(XSTRICT), .DI(XDI)) c0(.clk(sckc), .cs_n(pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), \
		.ba(pins[16:15]), .a(pins[14:2]), .dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(do0), .dq_o_oe(oe0)); \
	taito_sdram_model #(.STRICT(XSTRICT), .DI(XDI)) c1(.clk(sckc), .cs_n(~pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), \
		.ba(pins[16:15]), .a(pins[14:2]), .dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(do1), .dq_o_oe(oe1)); \
	`include "taito_sdram_side.svh" \
endmodule

`SIDE(side_de25, sdram, 1, R - DC, SKEW, `PAD25)
`SIDE(side_de10, sdram_de10, `DE10_STRICT, 3000, 0, SDRAM_CLK(sck))

module taito_sdram_tb;
	parameter integer SEED = 1, N = 2000, PH = 6533, R = 200, SKEW = 0, DC = 0;
	localparam integer H = 4684;           // half of 9.368 ns
	reg clk = 0, clk_pad = 0, init = 1;
	initial forever begin #H clk = 1; #H clk = 0; end
	initial begin #(H + PH); forever begin clk_pad = 1; #H clk_pad = 0; #H; end end
	wire done_n, done_o;
	side_de25 #(.N(N), .SEED(SEED), .R(R), .SKEW(SKEW), .DC(DC)) n(.clk(clk), .clk_pad(clk_pad), .init(init), .done(done_n));
	side_de10 #(.N(N), .SEED(SEED)) o(.clk(clk), .clk_pad(clk_pad), .init(init), .done(done_o));
	integer i, errs;
	initial begin
		repeat (10) @(posedge clk); #1 init = 0;
		wait (done_n && done_o);
		errs = n.c0.errors + n.c1.errors;
		$display("phase %0d ps, clock out + data in %0d ps, skew %0d ps: DE25 %0d reads checked, %0d written, %0d+%0d refreshes, longest gap %0d ns",
			PH, R, SKEW, n.checked, n.wrote, n.c0.refreshes, n.c1.refreshes, n.c0.worst_ref / 1000);
		$display("read ACTIVE to ack, clocks, ch1..ch4: DE25 %0d %0d %0d %0d, DE10 %0d %0d %0d %0d",
			n.lat[0], n.lat[1], n.lat[2], n.lat[3], o.lat[0], o.lat[1], o.lat[2], o.lat[3]);
		for (i = 0; i < 4; i = i + 1) if (n.lat[i] != o.lat[i] || n.lat[i] == 0) errs = errs + 1;
		if (n.wrong == 0 && o.wrong == 0 && errs == 0 && n.checked > N && n.wrote > 50 && n.c0.refreshes > 50 && n.c1.reads > 50)
			$display("PASS taito_sdram");
		else $display("FAIL taito_sdram: %0d wrong (DE10 %0d), %0d chip or latency errors", n.wrong, o.wrong, errs);
		$finish;
	end
	initial begin #(64'd2000000000); $display("FAIL taito_sdram: time out"); $finish; end
endmodule
