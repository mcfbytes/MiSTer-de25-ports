// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/setadowntown_sdram.sh: rtl/memory/sdram/sdram.sv in its DE25 form on the strict chip, beside its DE10 text on a chip that only keeps
// data: three ports ask at random, every answer is checked with a copy of the memory, and both must answer on the same clock.
`timescale 1ps/1ps
module setadowntown_sdram_tb;
parameter integer N = 20000, PH = 5208, R = 3000, OH = 1800, SEED = 7, BUSY = 0, QUICK = 0, LATE = 0;
localparam integer H = 5208;
reg clk = 0, ck = 0; always #(H) clk = ~clk;
initial begin #(H + PH); forever begin ck = 1; #(H) ck = 0; #(H); end end
reg init = 1, init10 = 1;
initial begin repeat (50) @(posedge clk); #1 init = 0; if (LATE != 0) repeat (LATE) @(posedge clk); else while (dut.up_cnt != dut.UP_CLOCKS - 11) @(posedge clk); #1 init10 = 0; end   // so that both start together

reg [25:1] addr [0:2]; reg [2:0] wl = 0, wh = 0, req = 0; reg [15:0] din [0:2];
wire [2:0] ack, ack10; wire [63:0] q, q10;
wire [12:0] A, A1; wire [1:0] BA, BA1; wire ML, MH, CS, WE, RAS, CAS, CKE, ML1, MH1, CS1, WE1, RAS1, CAS1, CKE1;
wire [15:0] DQ, DQ1, o, o1; wire oe, oe1;
sdram dut(.init(init), .clk(clk),
	.addr0(addr[0]), .wrl0(wl[0]), .wrh0(wh[0]), .din0(din[0]), .req0(req[0]), .ack0(ack[0]), .dout0(q),
	.addr1(addr[1]), .wrl1(wl[1]), .wrh1(wh[1]), .din1(din[1]), .req1(req[1]), .ack1(ack[1]), .dout1(),
	.addr2(addr[2]), .wrl2(wl[2]), .wrh2(wh[2]), .din2(din[2]), .req2(req[2]), .ack2(ack[2]), .dout2(),
	.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_BA(BA), .SDRAM_nCS(CS), .SDRAM_nWE(WE), .SDRAM_nRAS(RAS),
	.SDRAM_nCAS(CAS), .SDRAM_CLK(), .SDRAM_CKE(CKE));
sdram_de10 ref_(.init(init10), .clk(clk),
`ifdef CAPTURE
	.clk_capture(clk),
`endif
	.addr0(addr[0]), .wrl0(wl[0]), .wrh0(wh[0]), .din0(din[0]), .req0(req[0]), .ack0(ack10[0]), .dout0(q10),
	.addr1(addr[1]), .wrl1(wl[1]), .wrh1(wh[1]), .din1(din[1]), .req1(req[1]), .ack1(ack10[1]), .dout1(),
	.addr2(addr[2]), .wrl2(wl[2]), .wrh2(wh[2]), .din2(din[2]), .req2(req[2]), .ack2(ack10[2]), .dout2(),
	.SDRAM_DQ(DQ1), .SDRAM_A(A1), .SDRAM_DQML(ML1), .SDRAM_DQMH(MH1), .SDRAM_BA(BA1), .SDRAM_nCS(CS1), .SDRAM_nWE(WE1), .SDRAM_nRAS(RAS1),
	.SDRAM_nCAS(CAS1), .SDRAM_CLK(), .SDRAM_CKE(CKE1));
assign DQ  = (oe && !dut.dq_oe) ? o : 16'hzzzz;
assign DQ1 = (oe1 && !ref_.dq_oe) ? o1 : 16'hzzzz;
setadowntown_sdram_model #(.MB(16), .DC(R / 2), .DI(R - R / 2), .TOH(OH), .TUP(QUICK != 0 ? 0 : 200000000)) chip(.clk_pin(ck), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE),
	.ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(dut.dq_oe), .dq_o(o), .dq_o_oe(oe));
// the DE10's chip: its board's phase is its own affair, the words are there around the edge that takes them
setadowntown_sdram_model #(.MB(16), .STRICT(0), .TAC(8000), .TOH(7500)) chip10(.clk_pin(~clk), .cke(CKE1), .cs_n(CS1), .ras_n(RAS1), .cas_n(CAS1), .we_n(WE1),
	.ba(BA1), .a(A1), .dqm({MH1, ML1}), .dq_i(DQ1), .dq_i_oe(ref_.dq_oe), .dq_o(o1), .dq_o_oe(oe1));

// the same place as the model's: {column bit 9, bank, row bits 12 and 2:0, column}
function [15:0] at(input [25:1] w); at = {w[25], w[24:23], w[22], w[12:10], w[9:1]}; endfunction
reg [15:0] sh [0:65535];
integer i, wrong = 0, late = 0, done = 0, seed, gap [0:2], masks = 0; reg [2:0] busy = 0, isw = 0; reg up25 = 0, up10 = 0; time t25 = 0, t10 = 0;
integer since = 0; always @(posedge clk) if (!init10) since <= since + 1;
integer p; reg [15:0] w;
initial begin
	seed = SEED;
	for (i = 0; i < 65536; i = i + 1) begin w = $random(seed); sh[i] = w; chip.mem[i] = w; chip10.mem[i] = w; end
	for (i = 0; i < 3; i = i + 1) begin addr[i] = 0; din[i] = 0; gap[i] = 5 + i; end
end
function integer pick(input integer n); pick = $unsigned($random(seed)) % n; endfunction
always @(posedge clk) begin
	if (!up25 && dut.mode == 0 && dut.reset == 0) begin up25 = 1; t25 = $time;
		ref_.rfs_cnt = dut.rfs_cnt; ref_.rfs = dut.rfs; ref_.rfs2 = dut.rfs2; end      // the refresh counters start with the power, not with the chip
	if (!up10 && ref_.mode === 0 && ref_.reset == 0 && since > 20) begin up10 = 1; t10 = $time; end
	if (up25 && up10) begin
		if (t25 != t10) begin if (late == 0) $display("the two do not start together: %0t %0t", t25, t10); late = late + 1; end
		if (ack !== ack10) begin late = late + 1; if (late < 4) $display("  another clock for an answer at %0t", $time); end
		for (p = 0; p < 3; p = p + 1) if (busy[p]) begin
			if (ack[p] === req[p]) begin
				busy[p] = 0; done = done + 1; gap[p] = BUSY != 0 ? 1 : pick(60);
				if (isw[p]) begin
					if (wl[p]) sh[at(addr[p])][7:0] = din[p][7:0]; if (wh[p]) sh[at(addr[p])][15:8] = din[p][15:8];
				end else begin
					for (i = 0; i < 4; i = i + 1) if (q[16*i +: 16] !== sh[at(addr[p]) + i]) begin
						wrong = wrong + 1; if (wrong < 6) $display("  port %0d, word %h + %0d: %h, not %h, at %0t", p, addr[p], i, q[16*i +: 16], sh[at(addr[p]) + i], $time); end
					if (q !== q10) late = late + 1;
				end
			end
		end else if (gap[p] != 0) gap[p] = gap[p] - 1;
		else if (done < N) begin
			w = $random(seed); isw[p] <= #1 w[15:14] == 0; busy[p] = 1;
			wl[p] <= #1 w[15:14] == 0 && w[13:12] != 1; wh[p] <= #1 w[15:14] == 0 && w[13:12] != 2;
			addr[p] <= #1 {w[0], w[2:1], w[3], {9{w[3]}}, w[6:4], 7'($random(seed)), w[15:14] == 0 ? w[8:7] : 2'b00}; din[p] <= #1 $random(seed); req[p] <= #1 ~req[p];
			if (w[15:14] == 0 && ^w[13:12]) masks = masks + 1;
		end
	end
	if (done >= N && busy == 0) begin
		if (late != 0) wrong = wrong + 1;
		$display("phase %0d ps, round trip %0d ps, tOH %0d ps: %0d reads, %0d writes (%0d with a mask), %0d refreshes, longest gap %0d ns; %0d wrong, %0d on another clock, %0d chip errors",
			PH, R, OH, chip.reads, chip.writes, masks, chip.refreshes, chip.worst_ref / 1000, wrong, late, chip.errors);
		if (wrong == 0 && chip.errors == 0 && chip.reads > N / 2 && chip.writes > N / 8) $display("PASS setadowntown_sdram"); else $display("FAIL setadowntown_sdram");
		$finish;
	end
end
initial begin #(64'd1000 * (400000 + N * 1000)); $display("phase %0d: no end, %0d answers", PH, done); $display("FAIL setadowntown_sdram"); $finish; end
endmodule
