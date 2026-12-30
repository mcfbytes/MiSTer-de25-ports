// SPDX-License-Identifier: GPL-3.0-or-later
// The fabric LPDDR4 as the Saturn core sees it, for sat_ddr.sh: sys/de25/ddr_ll.sv before tb/de25/ddr_lat_tb.sv's model
// of the controller, at the qsf's settings (267 MHz port, 1333 MHz memory, AP1). sat_ddr_cal: its board figures.
`timescale 1ns/1ps
module sat_ddr_ll #(parameter AP=1, TOC=6, CYC=11, RL=28, BCYC=6, parameter real KP=3.753, TCK=0.75, FIX=14.0, PIPE=97.0, BFIX=80.0)
(input cclk, input [28:0] ad, input [7:0] bl, input rd_i, we, input [63:0] di, input [7:0] be, output busy, output [63:0] q, output v);
reg [63:0] mem [0:(1<<21)-1];
function [20:0] ix(input [28:0] a); ix = {a[23], a[20] | a[21], a[19:18], a[17] | a[21], a[16], a[14:0]}; endfunction
reg clk=0, rst=1, crst=1; always #(KP/2) clk=~clk;
initial begin repeat(20) @(posedge clk); #0.5 rst=0; repeat(4) @(posedge cclk); #0.5 crst=0; end
wire [39:0] awa, ara; wire [7:0] awl, arl, aru; wire awv, wv, wl, arv, rr; reg awr = 0, wr = 0, arr = 0, bv = 0, rv = 0, rl = 0;
wire [255:0] wd; wire [31:0] ws; reg [255:0] rd = 0; reg [255:0] mw;
ddr_ll #(.AP1(AP), .TO(TOC)) dll(.c_clk(cclk), .c_rst(crst), .c_req(1'b0), .c_address(ad), .c_burstcount(bl), .c_waitrequest(busy), .c_readdata(q),
 .c_readdatavalid(v), .c_read(rd_i), .c_writedata(di), .c_byteenable(be), .c_write(we),
 .clk(clk), .rst(rst), .run(~rst), .idle(), .drained(), .oob_ev(), .rerr(), .port_open(),
 .m_awid(), .m_awaddr(awa), .m_awlen(awl), .m_awuser(), .m_awvalid(awv), .m_awready(awr), .m_wdata(wd), .m_wstrb(ws), .m_wlast(wl),
 .m_wvalid(wv), .m_wready(wr), .m_bid(5'd0), .m_bresp(2'b00), .m_bvalid(bv), .m_bready(),
 .m_arid(), .m_araddr(ara), .m_arlen(arl), .m_aruser(aru), .m_arvalid(arv), .m_arready(arr),
 .m_rid(5'd0), .m_rdata(rd), .m_rresp(2'b00), .m_rlast(rl), .m_rvalid(rv), .m_rready(rr));
// ---- the DRAM: 8 banks of 4 KiB rows (two x16 dies side by side), open page; times in ns
localparam real tRCD = 18.0, tRP = 18.0, tWR = 18.0, tRAS = 42.0, tREFI = 3904.0, tRFC = 90.0;
real bank_t [0:7]; real act_t [0:7]; reg [16:0] row [0:7]; reg open_ [0:7];
real bus_t = 0, ref_t = tREFI, t, d; integer rb = 0, i, k, b;
initial for (i = 0; i < 8; i = i + 1) begin bank_t[i] = 0; act_t[i] = 0; row[i] = 0; open_[i] = 0; end
// one access of n beats at address a arriving at time t0; first: when its first 64 bytes are off the bus
task dram(input [39:0] a, input integer n, input isw, input ap, input real t0, output real first);
	begin
		while (ref_t < t0) begin   // per-bank refresh, in turn: the bank is closed and busy
			rb = (rb + 1) % 8; if (bank_t[rb] < ref_t) bank_t[rb] = ref_t; bank_t[rb] = bank_t[rb] + tRFC; open_[rb] = 0; ref_t = ref_t + tREFI / 8.0;
		end
		b = a[14:12]; t = (t0 > bank_t[b]) ? t0 : bank_t[b];
		if (!open_[b] || row[b] != a[31:15]) begin
			if (open_[b]) begin if (t < act_t[b] + tRAS) t = act_t[b] + tRAS; t = t + tRP; end
			act_t[b] = t; t = t + tRCD; row[b] = a[31:15]; open_[b] = 1;
		end
		if (t < bus_t) t = bus_t;
		k = (n + a[5] + 1) / 2;               // 64-byte column accesses, 8 memory clocks each
		bus_t = t + k * 8 * TCK;
		bank_t[b] = isw ? bus_t + RL * TCK + tWR : bus_t;
		if (ap) begin open_[b] = 0; bank_t[b] = ((bank_t[b] > act_t[b] + tRAS) ? bank_t[b] : act_t[b] + tRAS) + tRP; end
		first = t + RL * TCK + 2.5 + 8 * TCK;
	end
endtask
// ---- the port
real rq_t [0:63]; reg [39:0] rq_a [0:63]; reg [8:0] rq_n [0:63]; integer rq_w = 0, rq_r = 0, rb_i = 0;
real bq_t [0:63]; integer bq_w = 0, bq_r = 0; reg [39:0] wq_a [0:63]; reg [8:0] wq_n [0:63]; integer wq_w = 0, wq_r = 0, w_i = 0;
reg [288:0] wb [0:63]; reg [288:0] wt; integer wb_w = 0, wb_r = 0;   // W beats taken: AXI lets them come before their AW
always @(posedge clk) if (!rst) begin
	if (arv && arr) begin
		dram(ara, arl + 1, 1'b0, aru[0], $realtime + CYC * KP / 2 + (FIX + PIPE * TCK) / 2, d);
		rq_t[rq_w % 64] = d + (FIX + PIPE * TCK) / 2 + CYC * KP / 2; rq_a[rq_w % 64] = ara; rq_n[rq_w % 64] = arl + 1; rq_w = rq_w + 1;
	end
	if (awv && awr) begin wq_a[wq_w % 64] = awa; wq_n[wq_w % 64] = awl + 1; wq_w = wq_w + 1; end
	if (wv && wr) begin wb[wb_w % 64] = {wl, ws, wd}; wb_w = wb_w + 1; end
	while (wb_r < wb_w && wq_r < wq_w) begin
		wt = wb[wb_r % 64]; wb_r = wb_r + 1;
		for (k=0;k<4;k=k+1) mw[k*64 +: 64] = mem[ix(((wq_a[wq_r % 64] + w_i * 32)>>3)+k)];
		for (k = 0; k < 32; k = k + 1) if (wt[256 + k]) mw[k * 8 +: 8] = wt[k * 8 +: 8];
		for (k=0;k<4;k=k+1) mem[ix(((wq_a[wq_r % 64] + w_i * 32)>>3)+k)] = mw[k*64 +: 64];
		w_i = w_i + 1;
		if (wt[288]) begin
			dram(wq_a[wq_r % 64], wq_n[wq_r % 64], 1'b1, 1'b0, $realtime + CYC * KP / 2, d);
			bq_t[bq_w % 64] = $realtime + BCYC * KP + BFIX; bq_w = bq_w + 1; w_i = 0; wq_r = wq_r + 1;
		end
	end
	bv <= 0;
	if (bq_r < bq_w) if (bq_t[bq_r % 64] <= $realtime) begin bv <= 1; bq_r = bq_r + 1; end
	if (!rv || rr) begin
		rv <= 0;
		if (rq_r < rq_w) if (rq_t[rq_r % 64] + (rb_i / 2) * 8 * TCK <= $realtime + KP) begin
			rv <= 1; for (k=0;k<4;k=k+1) rd[k*64 +: 64] <= mem[ix(((rq_a[rq_r % 64] + rb_i * 32)>>3)+k)]; rl <= rb_i + 1 == rq_n[rq_r % 64];
			if (rb_i + 1 == rq_n[rq_r % 64]) begin rb_i = 0; rq_r = rq_r + 1; end else rb_i = rb_i + 1;
		end
	end
	arr <= rq_w - rq_r < 16; awr <= (wq_w - wq_r < 8) && (bus_t < $realtime + 400.0); wr <= wb_w - wb_r < 32;
end

endmodule

// random reads of 1, 4 and 16 words by a 125 MHz client, command taken to last word, against the board's measured means
module sat_ddr_cal;
reg clk = 0; always #4 clk = ~clk;
reg [28:0] a = 0; reg [7:0] n = 1; reg rd = 0; wire busy, v; wire [63:0] q; integer i, j, l, w, bad = 0, s = 7; real t0, sum, m;
sat_ddr_ll dut(.cclk(clk), .ad(a), .bl(n), .rd_i(rd), .we(1'b0), .di(64'd0), .be(8'd0), .busy(busy), .q(q), .v(v));
initial begin
	repeat (200) @(posedge clk);
	for (l = 0; l < 3; l = l + 1) begin
		n = l == 0 ? 1 : l == 1 ? 4 : 16; m = l == 0 ? 209.0 : l == 1 ? 232.0 : 338.0; sum = 0;
		for (i = 0; i < 4000; i = i + 1) begin
			#0.1 a = ($urandom(s) & 29'h1FFFFF) & ~(n - 1); rd = 1; @(posedge clk); while (busy) @(posedge clk); t0 = $realtime;
			#0.1 rd = 0; w = 0; while (w < n) begin @(posedge clk); if (v) w = w + 1; end
			sum = sum + $realtime - t0; repeat ($urandom(s) % 9) @(posedge clk);
		end
		sum = sum / 4000; $display("CAL %0d words | %0.1f ns in the model | %0.0f measured", n, sum, m);
		if (sum < 0.95 * m || sum > 1.05 * m) bad = 1;
	end
	$display("%0s", bad ? "FAIL the memory model is off the board's figures" : "PASS sat_ddr_cal: within 5 %"); $finish(0);
end
endmodule
