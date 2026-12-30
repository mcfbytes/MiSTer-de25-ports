// SPDX-License-Identifier: GPL-3.0-or-later
// The SH-4's small RAMs in their DE25 forms (rtl/sh4/sh4_cache_mem.sv) beside plain models, and sh4_cache.sv's two
// merged memories beside the separate ones, under the traffic sh4_cache.sv's write ports allow
`timescale 1ns/1ps
module aw_sh4ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer n = 0, bad = 0, i, seed;
reg en = 1;
// 1: the shallow forms: 16 x 32, a collision's read new (with either compare) or old
reg we; reg [3:0] wa, ra; reg [31:0] wd; wire [31:0] q0, q1, q2; reg [31:0] m [0:15], rn, ro;
sh4_ram_wt #(.AW(4), .DW(32), .BL(1))                u0 (.i_CLK(clk), .i_EN(en), .i_RADDR(ra), .i_WE(we), .i_BWE(1'b1), .i_WADDR(wa), .i_DI(wd), .o_DO(q0));
sh4_ram_wt #(.AW(4), .DW(32), .BL(1), .LATE_BYP(1))  u1 (.i_CLK(clk), .i_EN(en), .i_RADDR(ra), .i_WE(we), .i_BWE(1'b1), .i_WADDR(wa), .i_DI(wd), .o_DO(q1));
sh4_ram_wt #(.AW(4), .DW(32), .BL(1), .OLD(1))       u2 (.i_CLK(clk), .i_EN(en), .i_RADDR(ra), .i_WE(we), .i_BWE(1'b1), .i_WADDR(wa), .i_DI(wd), .o_DO(q2));
always @(posedge clk) if (en) begin rn <= (we && wa == ra) ? wd : m[ra]; ro <= m[ra]; if (we) m[wa] <= wd; end
// 2: the operand cache's tag with V and U; 3: the snoop's tag with V (an associative write's tag is the one there)
reg twe, vwe; reg [8:0] ta, tr; reg [18:0] td; reg [1:0] vd; wire [18:0] tq; wire [1:0] vq; wire [29:0] mq;
reg iwe, iv; reg [18:0] mt [0:511]; reg mv [0:511];
wire [18:0] iq; wire ivq; wire [19:0] im;
sh4_ram_wt #(.AW(9), .DW(19), .BL(1)) t0 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(twe), .i_BWE(1'b1), .i_WADDR(ta), .i_DI(td), .o_DO(tq));
sh4_ram_wt #(.AW(9), .DW(2),  .BL(1)) t1 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(vwe), .i_BWE(1'b1), .i_WADDR(ta), .i_DI(vd), .o_DO(vq));
sh4_ram_wt #(.AW(9), .DW(30), .BL(3)) t2 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(twe || vwe), .i_BWE({vwe, twe, twe}), .i_WADDR(ta),
	.i_DI({8'd0, vd, 1'b0, td}), .o_DO(mq));
sh4_ram_wt #(.AW(9), .DW(19), .BL(1)) s0 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(iwe), .i_BWE(1'b1), .i_WADDR(ta), .i_DI(td), .o_DO(iq));
sh4_ram_wt #(.AW(9), .DW(1),  .BL(1)) s1 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(iv),  .i_BWE(1'b1), .i_WADDR(ta), .i_DI(vd[0]), .o_DO(ivq));
sh4_ram_wt #(.AW(9), .DW(20), .BL(1)) s2 (.i_CLK(clk), .i_EN(en), .i_RADDR(tr), .i_WE(iv),  .i_BWE(1'b1), .i_WADDR(ta), .i_DI({vd[0], td}), .o_DO(im));
always @(posedge clk) if (en) begin if (iwe) mt[ta] <= td; if (iv) mv[ta] <= vd[0]; end
task chk(input x, input integer k); if (x) begin bad = bad + 1; if (bad < 6) $display("differs: %0d at %0t", k, $time); end endtask
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	for (i = 0; i < 16; i = i + 1) m[i] = 0;
	for (i = 0; i < 512; i = i + 1) begin mt[i] = 0; mv[i] = 0; end
	rn = 0; ro = 0; {we, twe, vwe, iwe, iv} = 0; wa = 0; ra = 0; wd = 0; ta = 0; tr = 0; td = 0; vd = 0;
	for (i = 0; i < 512; i = i + 1) begin @(negedge clk); {we, twe, vwe, iwe, iv} = 5'h1f; wa = i; ta = i; end    // (power-up 0)
	@(negedge clk); {we, twe, vwe, iwe, iv} = 0; @(negedge clk);
	repeat (300000) begin
		@(negedge clk);
		if (n > 2) begin
			chk(q0 !== rn, 0); chk(q1 !== rn, 1); chk(q2 !== ro, 2); chk(mq[18:0] !== tq, 3); chk(mq[21:20] !== vq, 4);
			chk(im[19] !== ivq, 5); chk(ivq && im[18:0] !== iq, 6);
		end
		en = ($random(seed) & 7) != 0;
		we = $random(seed); wa = $random(seed); ra = $random(seed); wd = $random(seed);
		ta = $random(seed) & 9'h107; tr = $random(seed) & 9'h107; td = $random(seed); vd = $random(seed);
		vwe = $random(seed); twe = vwe && ($random(seed) & 1); iv = $random(seed); iwe = iv && ($random(seed) & 1);
		if (iv && !iwe) begin if (vd[0] && mv[ta]) td = mt[ta]; else vd[0] = 0; twe = 0; end
		n = n + 1;
	end
	if (bad) $display("FAIL %0d wrong", bad); else $display("PASS sh4 RAMs: %0d clocks", n);
	$finish;
end
endmodule
