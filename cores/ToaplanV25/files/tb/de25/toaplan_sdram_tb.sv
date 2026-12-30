// SPDX-License-Identifier: GPL-3.0-or-later
// The core's SDRAM wrapper (toaplan_sdram: its refresh counter, its slots, the controller) on two chips of toaplan_sdram_model.
// Preload writes in both mirror banks, then random reads on every lane at once: each word is compared, each read's clocks counted.
// Built with MISTER_DE25 and as the DE10 text; PHASE, R, SKEW and DC in ps, as toaplan_sdram.sh gives them.
`timescale 1ps/1ps
`ifdef TP_V25
`define NG 4
`define GW 32
`else
`define NG 3
`define GW 64
`endif
module toaplan_sdram_tb;
int N = 2000, SEED = 1, PH = 9336, R = 0, SKEW = 0, DC = 0, FRAME = 5392;
parameter integer STRICT = 1;
localparam real H = 6172.84;               // half of 12.34568 ns
reg clk = 0, pad = 0;
initial begin
	void'($value$plusargs("n=%d", N)); void'($value$plusargs("seed=%d", SEED)); void'($value$plusargs("ph=%d", PH));
	void'($value$plusargs("r=%d", R)); void'($value$plusargs("skew=%d", SKEW)); void'($value$plusargs("dc=%d", DC)); void'($value$plusargs("frame=%d", FRAME));
	forever begin #(H) clk = 1; #(H) clk = 0; end
end
// the clock at the chip, from its own loop: a delayed copy of clk loses its edges once the delay passes half a period
initial begin #2; #(PH + DC - 2); forever begin #(H) pad = 1; #(H) pad = 0; end end

reg rst = 1, run = 0, sync = 0, pre = 0, prew = 0; reg [25:0] pa = 0; reg [15:0] pd = 0; wire idone, pbusy;
int unsigned fc = 0;
always @(posedge clk) begin fc <= (fc == FRAME - 1) ? 0 : fc + 1; sync <= fc == FRAME - 1; end
reg s0_rd = 0; reg [17:0] s0_a = 0; wire s0_dst, s0_busy; wire [15:0] s0_q;
reg [`NG-1:0] gq = 0, gc = 0; wire [`NG-1:0] gr, gv; reg [`NG-1:0][21:0] ga = 0; reg [`NG-1:0][7:0] gt = 0; wire [`NG-1:0][7:0] gtq; wire [`NG-1:0][`GW-1:0] gd;
reg [18:0] oa = 0; wire [7:0] od; wire ok;
wire [12:0] A; wire [1:0] BA; wire ncs, nras, ncas, nwe, ml, mh, cke; wire [15:0] dq;
toaplan_sdram #(
`ifndef TP_V25
	.FETCH_DIRECT(1), .OKI_AW(19),
`endif
	.CAP_DELAY(1)) dut (.clk(clk), .rst(rst), .run(run), .has_oki(1'b1),
`ifdef TP_V25
	.refresh_sync(sync), .fetch_inval(), .gfx_plane({2'd0, 2'd0}), .oki_addr(oa[17:0]),
`else
	.frame_sync(sync), .preload_read(1'b0), .preload_q(), .cpu_request(1'b0), .cpu_ready(), .cpu_addr(18'd0), .cpu_response(), .cpu_consume(1'b0), .cpu_data(), .oki_addr(oa),
`endif
	.preload(pre), .preload_write(prew), .preload_addr(pa), .preload_data(pd), .initialized(idone), .preload_busy(pbusy),
	.s0_rd(s0_rd), .s0_addr(s0_a), .s0_dst(s0_dst), .s0_busy(s0_busy), .s0_rdata(s0_q),
	.gfx_request(gq), .gfx_ready(gr), .gfx_addr(ga), .gfx_tag(gt), .gfx_response(gv), .gfx_consume(gc), .gfx_data(gd), .gfx_response_tag(gtq),
	.oki_data(od), .oki_ok(ok), .sdram_a(A), .sdram_ba(BA), .sdram_cs(ncs), .sdram_ras(nras), .sdram_cas(ncas), .sdram_we(nwe),
	.sdram_dqml(ml), .sdram_dqmh(mh), .sdram_cke(cke), .sdram_dq(dq));

// ---- the pads: the pins SKEW behind, the read words R - DC behind (their time is counted from the chip's own clock)
reg [20:0] pins = 21'h0E0000; reg [15:0] dqc = 0; reg drv = 0;
always @(ncs, nras, ncas, nwe, BA, A, mh, ml) pins <= #(SKEW) {ncs, nras, ncas, nwe, BA, A, mh, ml};
always @(dut.ram.dq_out) dqc <= #(SKEW) dut.ram.dq_out;
always @(dut.ram.dq_oe) drv <= #(SKEW) dut.ram.dq_oe;
wire [15:0] q0, q1; wire oe0, oe1; reg [15:0] q0d = 0, q1d = 0; reg oe0d = 0, oe1d = 0;
always @(q0) q0d <= #(R - DC) q0;  always @(q1) q1d <= #(R - DC) q1;
always @(oe0) oe0d <= #(R - DC) oe0;  always @(oe1) oe1d <= #(R - DC) oe1;
assign dq = oe0d ? q0d : oe1d ? q1d : 16'hzzzz;
toaplan_sdram_model #(.STRICT(STRICT), .CHIP(0)) c0(.clk(pad), .cs_n(pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), .ba(pins[16:15]), .a(pins[14:2]),
	.dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(q0), .dq_o_oe(oe0));
toaplan_sdram_model #(.STRICT(STRICT), .CHIP(1)) c1(.clk(pad), .cs_n(~pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), .ba(pins[16:15]), .a(pins[14:2]),
	.dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(q1), .dq_o_oe(oe1));

logic [15:0] put [int unsigned];
function automatic logic [15:0] want(input logic [25:0] w); w &= ~26'h0800000; return put.exists(int'(w)) ? put[int'(w)] : c0.fill(w); endfunction
int unsigned wrong = 0, seen = 0, done = 0, lat[6], mx[6], cnt[6];
longint unsigned h[6];
function automatic void got(input int l, input logic [63:0] d, input logic [63:0] e, input int unsigned k);
	seen++; cnt[l]++; lat[l] += k; if (k > mx[l]) mx[l] = k; h[l] = (h[l] ^ d) * 64'h100000001b3;
	if (d !== e) begin wrong++; if (wrong <= 5) $display("wrong lane %0d: %h, not %h", l, d, e); end
endfunction
int unsigned rs[6];
function automatic int unsigned rnd(input int l); rs[l] = rs[l] * 32'd1664525 + 32'd1013904223; return (rs[l] >> 9) ^ (rs[l] << 14); endfunction

task automatic cpu(); int unsigned k, x; logic [17:0] a;
	for (int i = 0; i < N; i++) begin
		x = rnd(0); a = (x[20:18] == 0) ? s0_a ^ 18'h3FC : (x[18]) ? s0_a + 18'd4 : x[17:0];
		while (s0_busy) @(posedge clk);
		s0_a <= a; s0_rd <= 1; @(posedge clk); s0_rd <= 0; k = 1; @(posedge clk);
		while (!s0_dst) begin @(posedge clk); k++; end
		for (int b = 0; b < 4; b++) begin got(0, {48'd0, s0_q}, {48'd0, want({8'd0, a[17:2], a[1:0] + 2'(b)})}, k); if (b < 3) @(posedge clk); end
		repeat (x[25:22]) @(posedge clk);
	end
	done++;
endtask
task automatic oki(); int unsigned k, x; logic [18:0] a;
	for (int i = 0; i < N / 4; i++) begin
		x = rnd(1); a = {`ifdef TP_V25 1'b0 `else x[18] `endif, x[17:0]}; if (a[18:1] == oa[18:1]) a[4] = ~a[4];
		oa <= a; k = 0; @(posedge clk); @(posedge clk);
		while (!ok) begin @(posedge clk); k++; end
		got(1, {56'd0, od}, {56'd0, a[0] ? want(26'h40000 + 26'(a[18:1])) >> 8 : want(26'h40000 + 26'(a[18:1])) & 16'hFF}, k);
		repeat (x[27:21]) @(posedge clk);
	end
	done++;
endtask
task automatic gfx(input int g); int unsigned k, x; logic [21:0] a; logic [25:0] w; logic [63:0] e;
	for (int i = 0; i < N; i++) begin
		x = rnd(2 + g); a = (x[24:23] == 0) ? {ga[g][21:12], x[11:0]} : x[21:0];
`ifdef TP_V25
		a[21] = 0; w = (g[0] ? 26'h1200000 : 26'h1000000) + {4'd0, a[21:5], a[3:1], 2'b00};
`else
		a[1:0] = 0; w = 26'h1000000 + 26'(a);
`endif
		ga[g] <= a; gt[g] <= 8'(i); gq[g] <= 1; k = 0;
		@(posedge clk); while (!gr[g]) @(posedge clk);
		gq[g] <= 0; while (!gv[g]) begin @(posedge clk); k++; end
		for (int b = 0; b < 4; b++) e[16*b +: 16] = want(w + 26'(b));
`ifdef TP_V25
		e = a[4] ? {32'd0, e[63:32]} : {32'd0, e[31:0]};
`endif
		got(2 + g, 64'(gd[g]), e, k); if (gtq[g] !== 8'(i)) wrong++;
		repeat (x[31:29]) @(posedge clk);
		gc[g] <= 1; @(posedge clk); gc[g] <= 0; @(posedge clk); @(posedge clk);
	end
	done++;
endtask
task automatic poke(input logic [25:0] w, input logic [15:0] d);
	for (int m = 0; m < 2; m++) begin
		while (pbusy) @(posedge clk);
		pa <= w ^ (m == 0 ? 26'd0 : 26'h0800000); pd <= d; prew <= 1; @(posedge clk); prew <= 0; @(posedge clk);
	end
	put[int'(w)] = d;
endtask
int errs; longint t_c = 0, ph_seen = -1;
always @(posedge clk) t_c = longint'($time);
always @(posedge pad) ph_seen = longint'($time) - t_c;
initial begin int unsigned x; logic [25:0] w;
	#1; for (int i = 0; i < 6; i++) begin rs[i] = SEED * 7919 + i * 104729; h[i] = 64'hcbf29ce484222325; end
	repeat (10) @(posedge clk); rst <= 0; @(posedge clk); while (!idone) @(posedge clk);
	pre <= 1; @(posedge clk);
	for (int i = 0; i < 600; i++) begin x = rnd(0);     // rows of the program, the samples and the graphics that the lanes then read
		w = x[31] ? {8'd0, x[17:0]} : x[30] ? 26'h1000000 + 26'(x[20:0]) : 26'h40000 + 26'(x[16:0]); if (x[29]) w[25:2] = 24'(i >> 2); poke(w, 16'(x >> 3));
		if (i % 64 == 0) repeat (x[24:20]) @(posedge clk);
	end
	while (pbusy) @(posedge clk); repeat (20) @(posedge clk); pre <= 0; repeat (4) @(posedge clk); run <= 1;
	repeat (4) @(posedge clk);
	fork
		cpu(); oki(); gfx(0); gfx(1); gfx(2);
`ifdef TP_V25
		gfx(3);
`endif
	join
	errs = c0.errors + c1.errors;
	if ((ph_seen - PH - DC) % 12346 != 0) begin errs++; $display("the bench's own phase is %0d, not %0d", ph_seen, PH + DC); end
	$display("INFO phase %0d ps, clock out + data in %0d, pins behind %0d, clock behind %0d: %0d words read, %0d writes, %0d ACTIVE", PH, R, SKEW, DC, seen, c0.writes, c0.acts);
	$display("INFO refreshes %0d and %0d, longest gap %0d ns, mean %0d ns (8192 in 64 ms: 7812)", c0.refreshes, c1.refreshes, c0.worst_ref / 1000, c0.mean_ref());
	for (int i = 0; i < 2 + `NG; i++) $display("LANE %0d words %0d hash %h", i, cnt[i], h[i]);
	for (int i = 0; i < 2 + `NG; i++) $display("CLOCKS %0d mean %0d.%02d longest %0d", i, lat[i] / cnt[i], (lat[i] % cnt[i]) * 100 / cnt[i], mx[i]);
	if (c0.mean_ref() > 7812 || c0.mean_ref() == 0) begin errs++; $display("CHIP0 too few refreshes"); end
	$display("%s toaplan_sdram: %0d words wrong, %0d limits broken", (wrong == 0 && errs == 0 && seen > 6 * N && c0.writes > 1000) ? "PASS" : "FAIL", wrong, errs);
	$finish;
end
initial begin #(64'd60000000000); $display("FAIL toaplan_sdram: time out"); $finish; end
endmodule
