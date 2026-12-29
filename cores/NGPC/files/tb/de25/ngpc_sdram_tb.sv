// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ngpc_sdram.sh: rtl/cart/ngp_cart_sdram.sv's DE25 form (dut) on the strict chip and its DE10 text (old) on a
// lenient one, the same requests on both: CPU reads, flash program and erase traffic, the loader, the background port.
`timescale 1ps/1ps
module ngpc_sdram_tb;
parameter integer SEED = 1, N = 20000, XRET = 5000, XRET_O = 10000, STRETCH = 1;
localparam integer T = 10172, KW = 12;     // clk_ram; the test's words per area

reg clk_ram = 0, clk_sys = 0;
wire clk_ph;
initial forever begin #(T/2) clk_ram = 1; #(T/2) clk_ram = 0; end
always @(posedge clk_ram) clk_sys = ~clk_sys;     // clk_sys rises with clk_ram, no synchroniser between them
assign #(T/2) clk_ph = clk_ram;

integer s = SEED;
reg         reset = 1;
reg         m_req = 0, m_we = 0, m_lane = 0, m_tag = 0, m_flash = 0;
reg  [24:0] m_addr = 0;
reg  [15:0] m_wd = 0;
reg   [1:0] m_be = 3;
reg         l_req = 0, b_req = 0, b_we = 0;
reg  [24:0] l_addr = 0, b_addr = 0;
reg  [15:0] l_wd = 0, b_wd = 0;
reg   [1:0] b_be = 3;
reg  [15:0] shadow [0:(1<<KW)-1];
integer     i, k, r, wrong = 0, slow = 0, worst = 0, hist [0:63];

wire        v_n, v_o, d_n, d_o, lr_n, lr_o, ld_n, ld_o, br_n, br_o, bd_n, bd_o;
wire [15:0] q_n, q_o, bq_n, bq_o;

`define PORTS(S) .clk_sys(clk_sys), .clk_ram(clk_ram), .reset_i(reset), .mem_req_i(m_req), .mem_we_i(m_we), \
	.mem_addr_i(m_addr), .mem_wdata_i(m_wd), .mem_be_i(m_be), .mem_lane_i(m_lane), .mem_tag_i(m_tag), .mem_flash_i(m_flash), \
	.mem_rdata_o(q_``S), .mem_rvalid_o(v_``S), .mem_done_o(d_``S), .load_req_i(l_req), .load_addr_i(l_addr), \
	.load_data_i(l_wd), .load_ready_o(lr_``S), .load_done_o(ld_``S), .bg_req_i(b_req), .bg_we_i(b_we), .bg_addr_i(b_addr), \
	.bg_wdata_i(b_wd), .bg_be_i(b_be), .bg_ready_o(br_``S), .bg_done_o(bd_``S), .bg_rdata_o(bq_``S), .SDRAM_DQ(dq_``S), \
	.SDRAM_A(a_``S), .SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_BA(ba_``S), .SDRAM_nCS(cs_``S), .SDRAM_nWE(we_``S), \
	.SDRAM_nRAS(ras_``S), .SDRAM_nCAS(cas_``S), .SDRAM_CKE(cke_``S), .SDRAM_CLK(ck_``S)
`define CHIP(S) .clk(ck_``S), .cke(cke_``S), .cs_n(cs_``S), .ras_n(ras_``S), .cas_n(cas_``S), .we_n(we_``S), .ba(ba_``S), \
	.a(a_``S), .dqm(a_``S[12:11]), .dq_i(dq_``S), .dq_o(o_``S), .dq_o_oe(oe_``S)

wire [15:0] dq_n, dq_o, o_n, o_o;
wire [12:0] a_n, a_o;
wire  [1:0] ba_n, ba_o;
wire        cs_n, we_n, ras_n, cas_n, cke_n, ck_n, oe_n, cs_o, we_o, ras_o, cas_o, cke_o, ck_o, oe_o;
assign dq_n = oe_n ? o_n : 16'hzzzz;
assign dq_o = oe_o ? o_o : 16'hzzzz;

ngp_cart_sdram      #(.CLK_FREQ_HZ(98304000)) dut(.clk_ph(clk_ph), `PORTS(n));
ngp_cart_sdram_de10 #(.CLK_FREQ_HZ(98304000)) old(`PORTS(o));
ngpc_sdram_model #(.XRET(XRET))            chip_n(`CHIP(n), .dq_i_oe(dut.u_sdram.u_core.dq_oe_q));
// the DE10 text takes DQ 3.5 clocks after READ registers (sdram.sv, DQ_CAPTURE_PIPELINE), so its word must still be there
// 1 clock after CL2's own edge: right for a way out and back of 7.7 to 14.3 ns with tAC 6 ns, tOH 2.5 ns
ngpc_sdram_model #(.STRICT(0), .XRET(XRET_O), .TAC(6000)) chip_o(`CHIP(o), .dq_i_oe(old.u_sdram.u_core.dq_oe_q));

task fail(input [8*40:1] what); begin
	wrong = wrong + 1; if (wrong <= 12) $display("FAIL %0s at %0t: word %h", what, $time, m_addr >> 1);
end endtask

// one mailbox transaction, held until both sides are done; the latency is the DE25 side's, in clk_sys
integer tn, to;
reg [15:0] gn, go;
task mem(input flash, input we, input [KW-1:0] w, input lane, input [15:0] d, input [1:0] be); begin
	@(posedge clk_sys);
	m_req <= 1; m_flash <= flash; m_we <= we; m_addr <= {w, lane}; m_lane <= lane; m_wd <= d; m_be <= be; m_tag <= ~m_tag;
	tn = -1; to = -1; k = 0;
	while (tn < 0 || to < 0) begin
		@(posedge clk_sys);
		k = k + 1;
		if (tn < 0 && k > 1 && d_n) begin tn = k; gn = q_n; if (!we && !v_n) fail("done without rvalid"); end
		if (to < 0 && k > 1 && d_o) begin to = k; go = q_o; end
		if (k > 4000) begin fail("no answer"); tn = k; to = k; end
	end
	m_req <= 0;
	if (we) begin
		if (be[0]) shadow[w][7:0]  = d[7:0];
		if (be[1]) shadow[w][15:8] = d[15:8];
	end else if (flash) begin
		if ((lane ? gn[15:8] : gn[7:0]) !== (lane ? shadow[w][15:8] : shadow[w][7:0])) fail("p1 read, DE25");
		if (gn !== go) fail("p1 read, DE25 and DE10 differ");
	end else begin
		if (gn !== shadow[w]) fail("p0 read, DE25");
		if (go !== shadow[w]) fail("p0 read, DE10");
		hist[tn > 63 ? 63 : tn] = hist[tn > 63 ? 63 : tn] + 1;
		if (tn > worst) worst = tn;
	end
	if (tn > to + STRETCH) slow = slow + 1;
end endtask

task load(input [KW-1:0] w, input [15:0] d); begin
	@(posedge clk_sys); while (!(lr_n && lr_o)) @(posedge clk_sys);
	l_req <= 1; l_addr <= {w, 1'b0}; l_wd <= d; shadow[w] = d;
	@(posedge clk_sys) l_req <= 0;
	fork begin @(posedge clk_sys); while (!ld_n) @(posedge clk_sys); end begin @(posedge clk_sys); while (!ld_o) @(posedge clk_sys); end join
end endtask

task bg(input we, input [KW-1:0] w, input [15:0] d, input [1:0] be); begin
	@(posedge clk_sys); while (!(br_n && br_o)) @(posedge clk_sys);
	b_req <= 1; b_we <= we; b_addr <= {w, 1'b0}; b_wd <= d; b_be <= be;
	@(posedge clk_sys) b_req <= 0;
	fork begin @(posedge clk_sys); while (!bd_n) @(posedge clk_sys); gn = bq_n; end begin @(posedge clk_sys); while (!bd_o) @(posedge clk_sys); end join
	if (we) begin if (be[0]) shadow[w][7:0] = d[7:0]; if (be[1]) shadow[w][15:8] = d[15:8]; end
	else if (gn !== shadow[w]) fail("p2 read, DE25");
end endtask

// a controller that stops answering ends the run here and not at the script's time limit
integer quiet = 0;
always @(posedge clk_sys) begin
	quiet = (d_n || ld_n || bd_n) ? 0 : quiet + 1;
	if (quiet > 40000) begin $display("FAIL no answer for 40000 clk_sys at %0t", $time); $finish; end
end

initial begin
	for (i = 0; i < 64; i = i + 1) hist[i] = 0;
	repeat (20) @(posedge clk_sys);
	reset <= 0;
	for (i = 0; i < (1 << KW); i = i + 1) load(i, $random(s));
	for (i = 0; i < N; i = i + 1) begin
		r = $random(s);
		case (r[3:0])
			0:       mem(1, 1, r[KW+3:4], 0, $random(s), 2'b11);           // an erase fill word
			1, 2:    mem(1, 1, r[KW+3:4], r[20], $random(s), r[20] ? 2'b10 : 2'b01);
			3, 4:    mem(1, 0, r[KW+3:4], r[20], 0, 2'b11);                // a program's read
			5:       bg(r[20], r[KW+3:4], $random(s), (r[22:21] == 0) ? 2'b11 : r[22:21]);
			default: mem(0, 0, r[KW+3:4], 0, 0, 2'b11);
		endcase
		repeat ($random(s) & 15) @(posedge clk_sys);
	end
	// idle: refresh alone
	#(200 * 64'd1000000);
	for (i = 0; i < (1 << KW); i = i + 1) mem(0, 0, i, 0, 0, 2'b11);
	$write("p0 clk_sys from request to done:");
	for (i = 0; i < 64; i = i + 1) if (hist[i] > 0) $write(" %0d:%0d", i, hist[i]);
	$display("\nworst %0d; answers more than %0d clk_sys after the DE10 text's: %0d; %0d reads, %0d writes, %0d refreshes, worst gap %0d ns",
		worst, STRETCH, slow, chip_n.reads, chip_n.writes, chip_n.refreshes, chip_n.worst_ref / 1000);
	if (wrong + chip_n.errors == 0 && worst < 24 && chip_n.worst_ref < 40000000 && chip_n.refreshes * 9 > $time / 1000000 - 220)
		$display("PASS ngpc_sdram seed %0d return %0d ps", SEED, XRET);
	else $display("FAIL ngpc_sdram seed %0d return %0d ps: %0d wrong, %0d chip errors", SEED, XRET, wrong, chip_n.errors);
	$finish;
end
endmodule
