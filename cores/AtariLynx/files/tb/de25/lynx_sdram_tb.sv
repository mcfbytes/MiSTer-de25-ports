// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/lynx_sdram.sh: rtl/sdram.sv's DE25 form (dut) and its DE10 text (old), each on two strict chip models, as
// AtariLynx.sv wires them: channel 1 writes a cartridge, paced by ioctl_wait; channel 3 reads it back.
`timescale 1ps/1ps
module lynx_sdram_tb;
parameter PH   = 11500;       // SDRAM_CLK's phase, ps
parameter N    = 40000;       // reads
parameter SEED = 1;
localparam T = 15625, KW = 13; // 8K words: four banks, 64 rows, 32 columns

reg clk = 1, clk_ph = 0;
always #(T/2.0) clk = ~clk;
initial begin #(PH); clk_ph = 1; forever #(T/2.0) clk_ph = ~clk_ph; end
integer s = SEED, k;

reg         init = 1, wr = 0, rd = 0, wt_n = 0, wt_o = 0;
reg  [25:0] wa = 0, ra = 0;
reg  [15:0] wd = 0;
reg  [15:0] mem [0:(1<<KW)-1];
wire        wrdy_n, wrdy_o, rdy_n, rdy_o;
wire [15:0] do_n, do_o;
initial for (k = 0; k < (1<<KW); k = k + 1) mem[k] = $random(s);
// word index -> chN_addr[26:1]: the controller takes the bank from bits 23:22 here, the row from 21:9
function [25:0] adr(input integer i);
	adr = {2'b00, i[12:11], 7'd0, i[10:5], 4'd0, i[4:0]};
endfunction

wire [15:0] dq_n, dq_o;
wire [12:0] a_n, a_o;
wire  [1:0] ba_n, ba_o;
wire        ql_n, qh_n, cs_n, we_n, ras_n, cas_n, ck_n, cke_n, ql_o, qh_o, cs_o, we_o, ras_o, cas_o, ck_o, cke_o;

sdram dut(.init(init), .clk(clk), .clk_sdram(clk_ph), .SDRAM_DQ(dq_n), .SDRAM_A(a_n), .SDRAM_DQML(ql_n), .SDRAM_DQMH(qh_n),
	.SDRAM_BA(ba_n), .SDRAM_nCS(cs_n), .SDRAM_nWE(we_n), .SDRAM_nRAS(ras_n), .SDRAM_nCAS(cas_n), .SDRAM_CKE(cke_n), .SDRAM_CLK(ck_n),
	.ch1_addr(wa), .ch1_dout(), .ch1_din(wd), .ch1_req(wr), .ch1_rnw(1'b0), .ch1_ready(wrdy_n),
	.ch2_addr(26'd0), .ch2_dout(), .ch2_din(32'd0), .ch2_req(1'b0), .ch2_rnw(1'b1), .ch2_ready(),
	.ch3_addr(ra), .ch3_dout(do_n), .ch3_din(16'd0), .ch3_req(rd), .ch3_rnw(1'b1), .ch3_ready(rdy_n));
sdram_de10 old(.init(init), .clk(clk), .SDRAM_DQ(dq_o), .SDRAM_A(a_o), .SDRAM_DQML(ql_o), .SDRAM_DQMH(qh_o),
	.SDRAM_BA(ba_o), .SDRAM_nCS(cs_o), .SDRAM_nWE(we_o), .SDRAM_nRAS(ras_o), .SDRAM_nCAS(cas_o), .SDRAM_CKE(cke_o), .SDRAM_CLK(ck_o),
	.ch1_addr(wa), .ch1_dout(), .ch1_din(wd), .ch1_req(wr), .ch1_rnw(1'b0), .ch1_ready(wrdy_o),
	.ch2_addr(26'd0), .ch2_dout(), .ch2_din(32'd0), .ch2_req(1'b0), .ch2_rnw(1'b1), .ch2_ready(),
	.ch3_addr(ra), .ch3_dout(do_o), .ch3_din(16'd0), .ch3_req(rd), .ch3_rnw(1'b1), .ch3_ready(rdy_o));

// the board's two chips share every pin but the select; de25_top drives the second with the first's complement
lynx_sdram_model #(.WLOG(16)) n0(.clk(ck_n), .a(a_n), .ba(ba_n), .ncs(cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n), .dqml(ql_n), .dqmh(qh_n), .dq(dq_n));
lynx_sdram_model #(.WLOG(16)) n1(.clk(ck_n), .a(a_n), .ba(ba_n), .ncs(~cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n), .dqml(ql_n), .dqmh(qh_n), .dq(dq_n));
// the DE10's clock is clk inverted, with that board's longer way to and from the pins
lynx_sdram_model #(.WLOG(16), .XRET(6500), .TAC(6000)) o0(.clk(ck_o), .a(a_o), .ba(ba_o), .ncs(cs_o), .nras(ras_o), .ncas(cas_o), .nwe(we_o), .dqml(ql_o), .dqmh(qh_o), .dq(dq_o));

time    t_init = 0, t_first = 0;
integer t_ref = 0, t_ref0 = 0, ref_max = 0, n_ref = 0, cyc = 0;
always @(posedge ck_n) if (!init) begin
	if (t_first == 0 && {ras_n, cas_n, we_n} != 3'b111 && t_init > 0) t_first = $time - t_init;
	if (!cs_n && {ras_n, cas_n, we_n} == 3'b001 && t_ref > 0 && cyc - t_ref > ref_max) ref_max = cyc - t_ref;
	if (!cs_n && {ras_n, cas_n, we_n} == 3'b001) begin t_ref = cyc; if (n_ref == 0) t_ref0 = cyc; n_ref = n_ref + 1; end
end

// read latency and data, and both forms edge by edge once their refresh counters agree (go)
reg     go = 0, busy = 0;
integer idx = 0, lat = 0, lmin = 999, lmax = 0, reads = 0, wrong = 0, diffs = 0, wrote = 0, gap;
always @(posedge clk) begin
	cyc <= cyc + 1;
	if (go && (rdy_n !== rdy_o || (rdy_n && do_n !== do_o))) begin
		diffs = diffs + 1;
		if (diffs < 5) $display("%0t: ready %b %b data %h %h (DE25, DE10)", $time, rdy_n, rdy_o, do_n, do_o);
	end
	if (busy) lat = lat + 1;
	if (busy && rdy_n) begin
		if (do_n !== mem[idx]) begin
			wrong = wrong + 1;
			if (wrong < 5) $display("%0t: word %0d read as %h, written as %h", $time, idx, do_n, mem[idx]);
		end
		if (lat < lmin) lmin = lat;
		if (lat > lmax) lmax = lat;
		reads = reads + 1; busy = 0;
	end
end

initial begin
	#(5 * 64'd1000000);
	@(posedge clk) init <= 0; t_init = $time;
	// the cartridge: a word every 7 clocks (the lane's shortest period, GAP + 2), or once both forms took the last;
	// AtariLynx.sv's ioctl_wait makes the real lane slower than this
	for (k = 0; k < (1<<KW); k = k + 1) begin
		@(posedge clk) begin wa <= adr(k); wd <= mem[k]; wr <= 1; wt_n = 1; wt_o = 1; end
		@(posedge clk) wr <= 0;
		gap = 1;
		while (wt_n || wt_o || gap < 6) begin
			@(posedge clk) gap = gap + 1;
			if (wrdy_n) wt_n = 0;
			if (wrdy_o) wt_o = 0;
		end
		wrote = wrote + 1;
	end
	// both idle and away from a refresh: line up the counters, so that the reads must match on every clock
	repeat (40) @(posedge clk);
	while (dut.refresh_count < 520 || dut.refresh_count > 980 || old.refresh_count < 520 || old.refresh_count > 980) @(posedge clk);
	#(T/4) old.refresh_count = dut.refresh_count;
	@(posedge clk) go = 1;
	for (k = 0; k < N; k = k + 1) begin
		gap = $random(s) & ((k & 64) ? 63 : 7);
		repeat (gap) @(posedge clk);
		@(posedge clk) begin idx = $random(s) & ((1<<KW)-1); ra <= adr(idx); rd <= 1; busy = 1; lat = 0; end
		@(posedge clk) rd <= 0;
		while (busy) @(negedge clk);
	end
	$display("%0d words written, %0d read, %0d wrong; DE25 and DE10 answers differ on %0d clocks; request to ready %0d to %0d clocks",
		wrote, reads, wrong, diffs, lmin, lmax);
	$display("first command %0d ns after init falls; %0d REFRESHes of chip 0 in %0d clocks, at most %0d apart", t_first / 1000, n_ref, cyc, ref_max);
	n0.report("DE25 0"); n1.report("DE25 1"); o0.report("DE10 0");
	if (n0.v_trcd + n0.v_trp + n0.v_trp_ref + n0.v_trc + n0.v_trfc + n0.v_trrd + n0.v_setup + n0.v_hold + n0.v_noact + n0.v_actopen + n0.v_refopen +
	    n0.v_dqclash + n1.v_trfc + n1.v_trp_ref + n1.v_refopen + n1.v_setup + n1.v_hold + n1.n_act + wrong + diffs == 0 && reads == N &&
	    n0.n_mode == 1 && n1.n_mode == 1 && n0.n_ref_pre_mrs == 2 && n1.n_ref_pre_mrs == 2 && t_first >= 200000000 &&
	    n_ref > 2 && (cyc - t_ref0) / (n_ref - 1) < 500 + 30 && n1.n_ref == n0.n_ref)
		$display("PASS lynx_sdram seed %0d phase %0d", SEED, PH);
	else $display("FAIL lynx_sdram seed %0d phase %0d", SEED, PH);
	$finish;
end
initial begin #(64'd200000 * 1000000); $display("FAIL lynx_sdram: time out"); $finish; end
endmodule

// the DE10's clock forwarder: datain_h 0, datain_l 1, so the pin is outclock inverted
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1) (input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
