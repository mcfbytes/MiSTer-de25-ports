// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/steel_sdram.sh: steel_sdram_backend with the DE25 form of steel_sdram_chip (n) on the strict chip and its DE10 text
// (o) on a lenient one, the same requests for both. Commands and answers must be equal on every clock, and every word right.
`timescale 1ps/1ps
module steel_sdram_tb;
// PH: the SDRAM clock's phase. R: clock out plus data in. CO: how much later than the clock pin the other pins change.
parameter integer SEED = 1, N = 200000, PH = 6000, R = 4200, CO = 0;
localparam integer H = 10965;              // half of 21.930 ns
reg clk = 0, clk_n = 0, clk_o = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_n = 1; #H clk_n = 0; #H; end end
initial begin #(H + 5482); forever begin clk_o = 1; #H clk_o = 0; #H; end end

integer s = SEED, i, k, wrong = 0, diffs = 0, words = 0, wrote = 0;
reg rst_n = 1, rst_o = 1, req = 0, we = 0, on = 0; reg [24:0] addr = 0; reg [15:0] wd = 0;
reg [15:0] ref_ [0:(1<<22)-1];
`define SIDE(S) \
wire [15:0] dq_``S, do_``S, out_``S; wire [12:0] a_``S; wire [1:0] ba_``S, m_``S; wire cs_``S, we_``S, ras_``S, cas_``S, oe_``S, dr_``S; \
wire acc_``S, ack_``S, err_``S, rdy_``S, busy_``S; wire [63:0] rd_``S; \
assign dq_``S = dr_``S ? out_``S : oe_``S ? do_``S : 16'hzzzz;
`define PORTS(S) .clk(clk), .reset(rst_``S), .request(req), .write(we), .address(addr), .write_data(wd), .write_strobes(2'b11), .accepted(acc_``S), \
	.acknowledged(ack_``S), .protocol_error(err_``S), .ready(rdy_``S), .busy(busy_``S), .read_data(rd_``S), .sdram_address(a_``S), .sdram_bank(ba_``S), \
	.sdram_dqm(m_``S), .sdram_cs_n(cs_``S), .sdram_ras_n(ras_``S), .sdram_cas_n(cas_``S), .sdram_we_n(we_``S), .sdram_drive(dr_``S), \
	.sdram_data_out(out_``S), .sdram_data_in(dq_``S)
`SIDE(n)
`SIDE(o)
steel_sdram_backend      dut(`PORTS(n));
steel_sdram_backend_de10 old(`PORTS(o));
wire [20:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, m_n};
assign #(CO) dn = dq_n;
assign #(CO) on_ = dr_n;
steel_sdram_model #(.DI(R)) chip_n(.clk_pin(clk_n), .cke(1'b1), .cs_n(pn[20]), .ras_n(pn[19]), .cas_n(pn[18]), .we_n(pn[17]), .ba(pn[16:15]),
	.a(pn[14:2]), .dqm(pn[1:0]), .dq_i(dn), .dq_i_oe(on_), .dq_o(do_n), .dq_o_oe(oe_n));
steel_sdram_model #(.STRICT(0), .DI(3000)) chip_o(.clk_pin(clk_o), .cke(1'b1), .cs_n(cs_o), .ras_n(ras_o), .cas_n(cas_o), .we_n(we_o), .ba(ba_o),
	.a(a_o), .dqm(m_o), .dq_i(dq_o), .dq_i_oe(dr_o), .dq_o(do_o), .dq_o_oe(oe_o));

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
wire [25:0] cn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, m_n, acc_n, ack_n, rdy_n, busy_n, err_n}, co = {cs_o, ras_o, cas_o, we_o, ba_o, a_o, m_o, acc_o, ack_o, rdy_o, busy_o, err_o};
// the board's second chip: its select is the inverse of the first one's, so a deselect must be a NOP for it
always @(posedge clk_n) if (cs_n === 1'b1 && {ras_n, cas_n, we_n} !== 3'b111) fail("a command to the second chip");
always @(negedge clk) if (on && cn !== co) begin diffs = diffs + 1; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, cn, co); end
initial begin
	#1; for (i = 0; i < (1<<22); i = i + 1) begin ref_[i] = (i * 40503) ^ (i >> 5) ^ 16'h5a3c; chip_n.mem[i] = ref_[i]; chip_o.mem[i] = ref_[i]; end
	repeat (10) @(posedge clk); #1 rst_n = 0;
	repeat (36) @(posedge clk); #1 rst_o = 0;      // the DE10 text makes six refreshes fewer: 36 clocks
	while (!(rdy_n && rdy_o)) @(posedge clk);
	on = 1;
	for (i = 0; i < N; i = i + 1) begin
		@(negedge clk);
		if (($random(s) & 7) == 0) repeat ($random(s) & 63) @(negedge clk);
		addr = (($random(s) & 3) == 0) ? addr + 25'd8 : $random(s); addr = addr % 25'h680000; we = ($random(s) & 3) == 0; wd = $random(s);
		addr[0] = 0; if (!we) addr[2:0] = 0;
		req = 1; k = 0;
		while (!(ack_n && ack_o) && k < 200) begin @(negedge clk); k = k + 1; end
		if (k == 200) begin fail("no answer"); i = N; end
		else if (we) begin ref_[addr[22:1]] = wd; wrote = wrote + 1; end
		else for (k = 0; k < 4; k = k + 1) begin
			words = words + 1;
			if (rd_n[16*k +: 16] !== ref_[addr[22:1] + k]) fail("a word, DE25");
			if (rd_o[16*k +: 16] !== ref_[addr[22:1] + k]) fail("a word, DE10");
		end
		req = 0; @(negedge clk);
	end
	repeat (2000) @(negedge clk);             // refresh alone
	for (i = 0; i < 24'h340000; i = i + 1) if (chip_n.mem[i] !== ref_[i]) fail("a word in the chip at the end");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d words read, %0d written, %0d refreshes, longest gap %0d ns",
		PH, R, CO, words, wrote, chip_n.refreshes, chip_n.worst_ref / 1000);
	if (wrong + diffs + chip_n.errors == 0 && words > N && wrote > N/8 && chip_n.refreshes > 50) $display("PASS steel_sdram");
	else $display("FAIL steel_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors);
	$finish;
end
endmodule
