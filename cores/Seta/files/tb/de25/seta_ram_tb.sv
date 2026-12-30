// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/seta_ram.sh: the memories with a DE25 form beside the DE10's text (seta_prot_pairlove) or a plain two-port RAM (seta_ram_tap),
// and the ROM loader's way to the DDR (seta_ldr_ddr) with an echo of the address, long waits and the rotator's writes on the same port.
`timescale 1ns/1ps
module seta_ram_tb;
reg clk = 0, clk_v = 0; always #5 clk = ~clk; always @(posedge clk) clk_v = ~clk_v;
integer seed = 11, wrong = 0, n, k; reg [31:0] x;
integer reads = 0, taps = 0, lds = 0, rots = 0;

// pairlove's cells: maincpu gives one request in five clocks or more and takes the word in the second clock after it
reg req = 0, we = 0, uds = 0, lds_ = 0; reg [8:0] addr = 0; reg [15:0] wdata = 0; wire [15:0] ra, rb;
seta_prot_pairlove      a(.clk(clk), .req(req), .we(we), .addr(addr), .wdata(wdata), .uds(uds), .lds(lds_), .rdata(ra));
seta_prot_pairlove_de10 b(.clk(clk), .req(req), .we(we), .addr(addr), .wdata(wdata), .uds(uds), .lds(lds_), .rdata(rb));

// the taps: every write to the RAM, their few words read all the time
reg t_lo = 0, t_hi = 0; reg [15:0] t_wa = 0, t_wd = 0; reg [1:0] ra2 = 0; reg [6:0] ra7 = 0; wire [15:0] q2, q7;
reg [15:0] big [0:65535];
seta_ram_tap #(.AW(16), .BASE(16'h6255), .LW(2)) t2(.clk(clk), .we_lo(t_lo), .we_hi(t_hi), .wa(t_wa), .wd(t_wd), .ra(ra2), .q(q2));
seta_ram_tap #(.AW(15), .BASE(15'h0080), .LW(7)) t7(.clk(clk), .we_lo(t_lo), .we_hi(t_hi), .wa(t_wa[14:0]), .wd(t_wd), .ra(ra7), .q(q7));
reg [15:0] big7 [0:32767];
always @(posedge clk) begin
	if (t_lo) begin big[t_wa][7:0] <= t_wd[7:0]; big7[t_wa[14:0]][7:0] <= t_wd[7:0]; end
	if (t_hi) begin big[t_wa][15:8] <= t_wd[15:8]; big7[t_wa[14:0]][15:8] <= t_wd[15:8]; end
	if (q2 !== big[16'h6255 + ra2]) begin wrong = wrong + 1; if (wrong < 9) $display("  an aim word at %0t", $time); end
	if (q7 !== big7[15'h0080 + ra7]) begin wrong = wrong + 1; if (wrong < 9) $display("  a word of the save file at %0t", $time); end
	taps = taps + 1; x = $random(seed);
	t_lo <= x[0]; t_hi <= x[1]; t_wd <= $random(seed); ra2 <= x[3:2]; ra7 <= x[10:4];
	t_wa <= x[12:11] == 0 ? 16'h6250 + x[16:13] : x[12:11] == 1 ? 16'h0070 + x[20:13] : x[31:16];
end

// the loader and the DDR
reg active = 0, lreq = 0, dbusy = 0, dready = 0; reg [27:0] laddr = 0; wire lbusy, lvalid, on, rd; wire [63:0] lq; reg [63:0] dout = 0; wire [28:0] dad;
reg rwe = 0, was = 0; integer wait_ = 0, k_ = 0, got = 0; reg pend = 0; reg [28:0] pad;
seta_ldr_ddr l(.clk(clk), .clk_v(clk_v), .active(active), .req(lreq), .addr(laddr), .busy(lbusy), .valid(lvalid), .rdata(lq), .on(on), .other_we(rwe),
	.DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_RD(rd), .DDRAM_DOUT(dout), .DDRAM_DOUT_READY(dready));
always @(posedge clk_v) begin : ddr
	reg [31:0] y; y = $random(seed);
	dready <= 0; dbusy <= y[1:0] == 0;
	if (was && !rwe && !on) begin wrong = wrong + 1; $display("  a held write withdrawn"); end
	if (was && on) begin wrong = wrong + 1; if (wrong < 9) $display("  the port taken from a held write at %0t", $time); end
	was <= rwe && dbusy && !on;
	if (rwe && !dbusy && !on) begin rwe <= 0; rots = rots + 1; end else if (!rwe) rwe <= y[4:2] == 0;
	if (rd && !on) begin wrong = wrong + 1; $display("  a read without the port"); end
	if (rd && !dbusy) begin if (pend) begin wrong = wrong + 1; $display("  two reads at once"); end pend <= 1; pad <= dad; wait_ <= 3 + y[9:5]; end
	else if (pend) begin if (wait_ == 0) begin pend <= 0; dready <= 1; dout <= {~pad, 6'h15, pad}; end else wait_ <= wait_ - 1; end
end
task bad(input [8*40:1] s); begin wrong = wrong + 1; if (wrong < 9) $display("  %0s at %0t", s, $time); end endtask

initial begin
	for (n = 0; n < 65536; n = n + 1) begin big[n] = 0; end
	for (n = 0; n < 32768; n = n + 1) big7[n] = 0;
	#1;
	for (n = 0; n < 512; n = n + 1) begin b.cur[n] = 16'(n * 77); a.cur[n] = 16'(n * 77); b.old[n] = 16'(n * 3); a.old[n] = 16'(n * 3); end
	fork
	begin
		for (n = 0; n < 40000; n = n + 1) begin
			@(posedge clk); #1; x = $random(seed);
			req = 1; we = x[0]; uds = x[1]; lds_ = x[2]; addr = x[3] ? {6'd5, x[6:4]} : x[15:7]; wdata = $random(seed);
			@(posedge clk); #1 req = 0;
			@(posedge clk); #1;
			if (!we) begin reads = reads + 1; if (ra !== rb) bad("pairlove: a read"); end
			repeat (3 + x[18:16]) @(posedge clk);
		end
		for (n = 0; n < 512; n = n + 1) if (a.cur[n] !== b.cur[n] || a.old[n] !== b.old[n]) bad("pairlove: the cells at the end");
	end
	begin : ldr integer i; reg bz; reg [63:0] want;
		repeat (6) begin
			repeat (200) @(posedge clk); #1 active = 1;
			for (i = 0; i < 500; i = i + 1) begin
				lreq = 1; laddr = {25'(i * 12345), 3'd0};
				bz = 1; while (bz) begin bz = lbusy; @(posedge clk); #1; end
				lreq = 0; want = {~{4'd3, laddr[27:3]}, 6'h15, 4'd3, laddr[27:3]};
				while (!lvalid) begin @(posedge clk); #1; end
				if (lq !== want) bad("the loader's word"); lds = lds + 1;
				@(posedge clk); #1;
			end
			active = 0; repeat (20) @(posedge clk); if (on) bad("the port not given back");
		end
	end
	join
	$display("%0d reads of pairlove, %0d clocks of the taps, %0d loader reads, %0d rotator writes between them, %0d wrong", reads, taps, lds, rots, wrong);
	if (wrong == 0 && reads > 9000 && lds == 3000 && rots > 100) $display("PASS seta_ram"); else $display("FAIL seta_ram");
	$finish;
end
initial begin #20000000 $display("FAIL seta_ram: no end"); $finish; end
endmodule
