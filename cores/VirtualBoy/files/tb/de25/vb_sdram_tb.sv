// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/vb_sdram.sh: de25/rtl/sdram_a5.sv (dut) and the DE10's rtl/Mem/sdram.sv (old, renamed sdram_de10) on one
// random stream of requests and refresh pulses, each on its own strict chip model. After both have started up, every
// answer and every command on the pins must be the same in every clock, and the board's chip must see no violation.
`timescale 1ps/1ps
module vb_sdram_tb;
parameter PH    = 8000;       // SDRAM_CLK's phase, ps (de25/core_mhz)
parameter XRET  = 5000;       // the board's way back from the chip, ps
parameter N     = 60000;      // accesses
parameter SEED  = 1;
localparam T = 12500;

reg clk = 1, clk_ph = 0, clk_de10 = 1;
always #(T/2) clk = ~clk;
initial begin #(PH); clk_ph = 1; forever #(T/2) clk_ph = ~clk_ph; end
initial begin #(T - 1875); clk_de10 = 1; forever #(T/2) clk_de10 = ~clk_de10; end   // clk 1.875 ns early

integer s = SEED, r;
reg         reset = 1, refresh = 0;
reg   [2:0] req = 0, we = 0;
reg  [25:0] addr [0:2];
reg  [15:0] din [0:2];
reg   [1:0] be [0:2];
wire  [2:0] busy_n, busy_o, rdy_n, rdy_o;
wire [15:0] d0_n, d1_n, d2_n, d0_o, d1_o, d2_o, dq_n, dq_o;
wire        done_n, done_o, idle_n, idle_o;
wire [12:0] a_n, a_o;
wire  [1:0] ba_n, ba_o;
wire        ck_n, ck_o, cke_n, cke_o, ql_n, qh_n, ql_o, qh_o, cs_n, cs_o, ras_n, cas_n, we_n, ras_o, cas_o, we_o;

sdram dut(.clk(clk), .clk_pin(clk_ph), .reset(reset), .refresh(refresh),
	.p0_req(req[0]), .p0_we(we[0]), .p0_addr(addr[0]), .p0_din(din[0]), .p0_be(be[0]), .p0_dout(d0_n), .p0_busy(busy_n[0]), .p0_ready(rdy_n[0]),
	.p1_req(req[1]), .p1_we(we[1]), .p1_addr(addr[1]), .p1_din(din[1]), .p1_be(be[1]), .p1_dout(d1_n), .p1_busy(busy_n[1]), .p1_ready(rdy_n[1]),
	.p2_req(req[2]), .p2_we(we[2]), .p2_addr(addr[2]), .p2_din(din[2]), .p2_be(be[2]), .p2_dout(d2_n), .p2_busy(busy_n[2]), .p2_ready(rdy_n[2]),
	.init_done(done_n), .idle(idle_n), .SDRAM_CLK(ck_n), .SDRAM_CKE(cke_n), .SDRAM_A(a_n), .SDRAM_BA(ba_n), .SDRAM_DQ(dq_n),
	.SDRAM_DQML(ql_n), .SDRAM_DQMH(qh_n), .SDRAM_nCS(cs_n), .SDRAM_nCAS(cas_n), .SDRAM_nRAS(ras_n), .SDRAM_nWE(we_n));
vb_sdram_model #(.WLOG(16), .XRET(XRET)) chip_n(.clk(ck_n), .a(a_n), .ba(ba_n), .ncs(cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n),
	.dqml(ql_n), .dqmh(qh_n), .dq(dq_n));

// the DE10's module: a -7 part, its figures as rtl/Mem/sdram.sv has them
sdram_de10 old(.clk(clk), .clk_pin(clk_de10), .reset(reset), .refresh(refresh),
	.p0_req(req[0]), .p0_we(we[0]), .p0_addr(addr[0]), .p0_din(din[0]), .p0_be(be[0]), .p0_dout(d0_o), .p0_busy(busy_o[0]), .p0_ready(rdy_o[0]),
	.p1_req(req[1]), .p1_we(we[1]), .p1_addr(addr[1]), .p1_din(din[1]), .p1_be(be[1]), .p1_dout(d1_o), .p1_busy(busy_o[1]), .p1_ready(rdy_o[1]),
	.p2_req(req[2]), .p2_we(we[2]), .p2_addr(addr[2]), .p2_din(din[2]), .p2_be(be[2]), .p2_dout(d2_o), .p2_busy(busy_o[2]), .p2_ready(rdy_o[2]),
	.init_done(done_o), .idle(idle_o), .SDRAM_CLK(ck_o), .SDRAM_CKE(cke_o), .SDRAM_A(a_o), .SDRAM_BA(ba_o), .SDRAM_DQ(dq_o),
	.SDRAM_DQML(ql_o), .SDRAM_DQMH(qh_o), .SDRAM_nCS(cs_o), .SDRAM_nCAS(cas_o), .SDRAM_nRAS(ras_o), .SDRAM_nWE(we_o));
vb_sdram_model #(.WLOG(16), .XRET(3000), .TAC(6000), .TRCD(21000), .TRP(21000), .TRC(63000), .TRFC(63000)) chip_o(.clk(ck_o), .a(a_o),
	.ba(ba_o), .ncs(cs_o), .nras(ras_o), .ncas(cas_o), .nwe(we_o), .dqml(ql_o), .dqmh(qh_o), .dq(dq_o));

// requests: a level held until it is accepted, the address new for each one; refresh pulses three at a time every 16 us
reg     go = 0;
integer accesses = 0, diffs = 0, p, clocks = 0;
initial for (p = 0; p < 3; p = p + 1) begin addr[p] = 0; din[p] = 0; be[p] = 3; end
always @(posedge clk) begin
	go <= done_n && done_o;
	if (go) begin
		clocks <= clocks + 1;
		refresh <= (clocks % 1280 < 6) && clocks[0];
		for (p = 0; p < 3; p = p + 1) begin
			if (req[p] && !busy_n[p]) begin req[p] <= 0; accesses = accesses + 1; end
			else if (!req[p]) begin
				r = $random(s);
				if (accesses < N && r[4:0] < ((clocks[13:12] == 0) ? 24 : (p == 2) ? 6 : 3)) begin
					req[p] <= 1; we[p] <= r[5] && (p != 0); be[p] <= (r[7:6] == 0) ? 2'b11 : r[7:6];
					addr[p] <= r[8] ? $random(s) : {$random(s)} % 512; din[p] <= $random(s);
				end
			end
		end
	end
end

wire [2:0] cmd_n = {ras_n, cas_n, we_n}, cmd_o = cs_o ? 3'b111 : {ras_o, cas_o, we_o};
wire       addressed = cmd_n == 3'b011 || cmd_n == 3'b101 || cmd_n == 3'b100;
always @(posedge clk) if (go) begin
	if (busy_n !== busy_o || rdy_n !== rdy_o || idle_n !== idle_o || (rdy_n[0] && d0_n !== d0_o) || (rdy_n[1] && d1_n !== d1_o) ||
	    (rdy_n[2] && d2_n !== d2_o)) begin
		diffs = diffs + 1;
		if (diffs < 5) $display("%0t: busy %b %b ready %b %b idle %b %b dout %h %h  %h %h  %h %h (DE25, DE10)", $time, busy_n, busy_o,
			rdy_n, rdy_o, idle_n, idle_o, d0_n, d0_o, d1_n, d1_o, d2_n, d2_o);
	end
	if (cmd_n !== cmd_o || (addressed && {ba_n, a_n} !== {ba_o, a_o}) || (cmd_n == 3'b100 && dq_n !== dq_o)) begin
		diffs = diffs + 1;
		if (diffs < 5) $display("%0t: command %b %b bank %h %h address %h %h data %h %h (DE25, DE10)", $time, cmd_n, cmd_o, ba_n, ba_o,
			a_n, a_o, dq_n, dq_o);
	end
end

integer bad;
initial begin
	#(20 * T + 1); @(posedge clk); reset <= 0;
	wait (accesses >= N);
	repeat (40) @(posedge clk);
	chip_n.report("DE25"); chip_o.report("DE10");
	bad = diffs + chip_n.v_setup + chip_n.v_hold + chip_n.v_trcd + chip_n.v_trp + chip_n.v_trp_ref + chip_n.v_trc + chip_n.v_trfc +
		chip_n.v_trrd + chip_n.v_noact + chip_n.v_actopen + chip_n.v_refopen + chip_n.v_dqclash;
	if (chip_n.n_ref_pre_mrs != 8 || chip_n.n_mode != 1 || chip_n.n_pre != 1) begin bad = bad + 1; $display("start-up sequence wrong"); end
	// every fourth stretch asks for more than the console can, so pulses are lost, on the DE10 too: here the rate must still
	// be the chip's own (8192 in 64 ms, one in 625 clocks) and the DE10's count; vb_cart_tb.sv checks that none is lost there
	$display("refreshes: %0d in %0d clocks, the chip needs %0d, the DE10 %0d", chip_n.n_ref - 8, clocks, clocks / 625, chip_o.n_ref - 2);
	if ((chip_n.n_ref - 8) * 625 < clocks || chip_n.n_ref - 8 != chip_o.n_ref - 2) begin bad = bad + 1; $display("refresh count wrong"); end
	$display("%0s: phase %0d ps, seed %0d: %0d accesses, %0d differences from the DE10 text, %0d faults in all",
		bad == 0 ? "PASS" : "FAIL", PH, SEED, accesses, diffs, bad);
	$finish;
end
initial begin #(64'd60000000000); $display("FAIL: timeout, %0d accesses", accesses); $finish; end
endmodule
