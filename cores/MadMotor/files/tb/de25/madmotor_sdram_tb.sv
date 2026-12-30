// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/madmotor_sdram.sh: the core's madmotor_sdram with its JTFRAME controller at 60 MHz against the board's chip with pad delays.
// Words are loaded with the loader's handshake, then read back four at a time, at random, with cancelled reads between.
`timescale 1ns/1ps
module test;
localparam real PER = 16.6667, PH = `PH_NS, TCK = `TPAD_CK, TCM = `TPAD_CK + 0.5, TIN = `TPAD_IN;
localparam integer LOAD = `RUN_US > 3000 ? 6000 : 1500;
reg clk = 0, clk_ph = 0, rst = 1; always #(PER/2.0) clk = ~clk; always @(clk) clk_ph <= #(PH) clk;
wire clk_dq = `CLK_DQ;
wire init, mem_ok, load_ok; reg mem_req = 0, load_mode = 1, load_req = 0, host_reset = 0; reg [23:0] mem_addr = 0, load_addr = 0; reg [15:0] load_data = 0; wire [63:0] mem_data;
wire [15:0] dq_f, dq_c; wire [12:0] a; wire [1:0] ba, dqm; wire nwe, ncas, nras, ncs, cke;
madmotor_sdram #(.SYS_HZ(60000000)) uut(.clk(clk), .reset(rst), .host_reset(host_reset), .initializing(init), .mem_req(mem_req), .mem_addr(mem_addr), .mem_ok(mem_ok), .mem_data(mem_data),
	.load_mode(load_mode), .load_req(load_req), .load_addr(load_addr), .load_data(load_data), .load_mask(2'b00), .load_ok(load_ok), .clk_dq(clk_dq), .sdram_dq(dq_f), .sdram_a(a), .sdram_ba(ba),
	.sdram_dqml(dqm[0]), .sdram_dqmh(dqm[1]), .sdram_nwe(nwe), .sdram_ncas(ncas), .sdram_nras(nras), .sdram_ncs(ncs), .sdram_cke(cke));
// the pads: each direction has its own delay
wire oe = uut.controller.dq_oe; reg ck_r = 0, oe_r = 0; reg [21:0] cm_r = 0; reg [15:0] dqo_r = 0, dqi_p = 0;
wire [21:0] cm = {cke, ncs, nras, ncas, nwe, ba, dqm, a}; wire [15:0] dqo = uut.controller.dq_pad;
always @(clk_ph) ck_r <= #(TCK) clk_ph;
always @(cm) cm_r <= #(TCM) cm;
always @(dqo) dqo_r <= #(TCM) dqo;
always @(oe) oe_r <= #(TCM) oe;
assign dq_c = oe_r ? dqo_r : 16'hzzzz;
always @(dq_c) dqi_p <= #(TIN) dq_c;
assign dq_f = oe ? 16'hzzzz : dqi_p;
integer errors, reads, writes, acts, refreshes, long_acts;
madmotor_sdram_strict #(.ROWS_SIM(12), .ROWS_ALL(1)) chip(.clk(ck_r), .cke(cm_r[21]), .ncs(cm_r[20]), .nras(cm_r[19]), .ncas(cm_r[18]), .nwe(cm_r[17]), .ba(cm_r[16:15]), .dqm(cm_r[14:13]),
	.a(cm_r[12:0]), .dq(dq_c), .fpga_oe(oe_r), .errors(errors), .reads(reads), .writes(writes), .acts(acts), .refreshes(refreshes), .long_acts(long_acts));
reg go = 0; real t_ref = 0, gap = 0; integer rq = 0; time t0;
always @(refreshes) begin if (go && t_ref > 0 && $realtime - t_ref > gap) gap = $realtime - t_ref; t_ref = $realtime; end
reg [23:0] at [0:LOAD-1]; reg [15:0] v [0:LOAD-1];
integer i, j, k, t, n = 0, bad = 0, most = 0, shown = 0, r0; reg [63:0] want; reg [31:0] x;
initial begin
	repeat (30) @(posedge clk); rst <= 0; repeat (3) @(posedge clk);
	while (init) @(posedge clk);
	go = 1; r0 = refreshes; t0 = $time;
	for (i = 0; i < LOAD; i = i + 1) begin
		// eight banks' worth of rows, whole groups of four
		if (i % 4 == 0) x = $random;
		at[i] = {x[1:0], 1'b0, x[13:5], x[23:15], 1'b0, i[1:0]}; at[i][11] = 1'b0; v[i] = $random;
		@(posedge clk) load_addr <= at[i]; load_data <= v[i]; load_req <= 1; t = 0;
		@(posedge clk); while (!load_ok && t < 3000) begin @(posedge clk); t = t + 1; end
		if (t == 3000) begin $display("FAIL the loader waits for ever"); $finish; end
		load_req <= 0; @(posedge clk); while (load_ok) @(posedge clk); repeat ({$random} % 5) @(posedge clk);
	end
	repeat (20) @(posedge clk); load_mode <= 0;
	while ($realtime - t0 < `RUN_US * 1000.0) begin
		i = ({$random} % (LOAD / 4)) * 4;
		@(posedge clk) mem_addr <= at[i]; mem_req <= 1; t = 0;
		if ({$random} % 16 == 0) begin repeat ({$random} % 12) @(posedge clk); mem_req <= 0; end                 // a read that nobody waits for
		else begin
			@(posedge clk); while (!mem_ok && t < 3000) begin @(posedge clk); t = t + 1; end
			if (t == 3000) begin $display("FAIL a read waits for ever"); $finish; end
			if (t > most) most = t;
			for (k = 0; k < 4; k = k + 1) begin
				want[15:0] = 16'hxxxx; for (j = LOAD - 1; j >= 0; j = j - 1) if (at[j] == at[i] + k) begin want[15:0] = v[j]; j = -1; end   // the last one written
				n = n + 1; if (mem_data[16*k +: 16] !== want[15:0]) begin bad = bad + 1; if (shown < 5) begin shown = shown + 1; $display("  word %h: %h, not %h at %0t", at[i] + k, mem_data[16*k +: 16], want[15:0], $time); end end
			end
			mem_req <= 0;
		end
		@(posedge clk); if ({$random} % 4 == 0) repeat ({$random} % 60) @(posedge clk);
	end
	$display("chip: %0d errors, %0d reads, %0d writes, %0d refreshes, one each %0.0f ns, longest gap %0.0f ns; %0d words checked, %0d wrong, longest wait %0d clocks",
		errors, reads, writes, refreshes - r0, ($realtime - t0) / (refreshes - r0 + 1), gap, n, bad, most);
	if (errors == 0 && bad == 0 && n > 1000 && writes == LOAD && ($realtime - t0) / (refreshes - r0 + 1) < 7812.5) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
