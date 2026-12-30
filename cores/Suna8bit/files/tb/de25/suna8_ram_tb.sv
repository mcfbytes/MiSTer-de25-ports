// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/suna8_ram.sh: the DE25 forms of dpram_hs, hiscore and suna8_sprite_ram beside their DE10 texts (*_de10). The DE25
// copies are edited to give X where the block RAM leaves a read undefined, so an X that reaches an output is seen.
`timescale 1ns/1ps
module suna8_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 1, i, k, wrong = 0, hits = 0, plain = 0;
task fail(input [8*48:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask

// ---- dpram_hs: old data to the other port on the DE10, new data here; everything else alike
reg [4:0] aa = 0, ab = 0; reg wa = 0, wb = 0; reg [7:0] da = 0, db = 0; wire [7:0] qa, qb, pa, pb;
dpram_hs      #(.dWidth(8), .aWidth(5)) d1(.clk(clk), .addr_a(aa), .we_a(wa), .d_a(da), .q_a(qa), .addr_b(ab), .we_b(wb), .d_b(db), .q_b(qb));
dpram_hs_de10 #(.dWidth(8), .aWidth(5)) d0(.clk(clk), .addr_a(aa), .we_a(wa), .d_a(da), .q_a(pa), .addr_b(ab), .we_b(wb), .d_b(db), .q_b(pb));
reg ca = 0, cb = 0; reg [7:0] ea = 0, eb = 0; reg don = 0;
always @(posedge clk) begin ca <= wb && !wa && aa == ab; cb <= wa && !wb && aa == ab; ea <= db; eb <= da; end
always @(negedge clk) if (don) begin
	if (qa !== (ca ? ea : pa)) fail("dpram_hs port a"); if (qb !== (cb ? eb : pb)) fail("dpram_hs port b");
	if (ca || cb) hits = hits + 1; else plain = plain + 1;
	aa = $random(s); ab = ($random(s) & 3) ? $random(s) : aa; da = $random(s); db = $random(s); wa = ($random(s) & 3) == 0;
	wb = ($random(s) & 3) == 0 && !(wa && aa == ab);        // two writes to one word: undefined on both boards
end

// ---- suna8_sprite_ram: alike on every clock, the renderer's snapshot in play
reg srst = 1, sw = 0, ss = 0; reg [15:0] sa = 0, sr = 0; reg [7:0] sd = 0; wire [7:0] c1, c0, r1, r0; wire b1, b0, x1, x0; reg son = 0;
`define SP(n) .clk(clk), .reset(srst), .wr_en(sw), .wr_addr(sa), .wr_data(sd), .cpu_rd_addr(sa), .cpu_rd_data(c``n), \
	.renderer_rd_addr(sr), .renderer_rd_data(r``n), .snapshot_start(ss), .snapshot_busy(b``n), .collision_seen(x``n)
suna8_sprite_ram      s1(`SP(1));
suna8_sprite_ram_de10 s0(`SP(0));
integer cols = 0;
always @(negedge clk) if (son) begin
	if ({c1, r1, b1, x1} !== {c0, r0, b0, x0}) fail("suna8_sprite_ram");
	if (sw && b0 && s0.renderer_port_addr == sa[14:0]) cols = cols + 1;
	sw = $random(s); sd = $random(s); sr = $random(s);
	sa = ($random(s) & 1) ? $random(s) : {1'b0, s0.renderer_port_addr + 15'd1};     // half of the writes just ahead of the copy
end

// ---- hiscore, alike on every clock: entries and scores loaded, restored, taken again and sent back
reg hr = 1, up = 0, dl = 0, wr = 0, osd = 0; reg [24:0] ad = 0; reg [7:0] ix = 0, hd = 0, gq = 0; reg [7:0] game [0:255];
wire [15:0] ra1, ra0; wire [7:0] t1, t0, g1, g0; wire w1, w0, p1, p0, u1, u0, ri1, ri0, wi1, wi0, cf1, cf0; reg hon = 0; integer reqs = 0;
`define HS(n) .clk(clk), .paused(p``n), .reset(hr), .autosave(1'b1), .ioctl_upload(up), .ioctl_upload_req(u``n), .ioctl_download(dl), \
	.ioctl_wr(wr), .ioctl_addr(ad), .ioctl_index(ix), .OSD_STATUS(osd), .data_from_hps(hd), .data_from_ram(gq), .ram_address(ra``n), \
	.data_to_hps(t``n), .data_to_ram(g``n), .ram_write(w``n), .ram_intent_read(ri``n), .ram_intent_write(wi``n), .pause_cpu(p``n), .configured(cf``n)
hiscore      #(.HS_ADDRESSWIDTH(16), .HS_SCOREWIDTH(9), .CFG_ADDRESSWIDTH(4), .CFG_LENGTHWIDTH(2)) h1(`HS(1));
hiscore_de10 #(.HS_ADDRESSWIDTH(16), .HS_SCOREWIDTH(9), .CFG_ADDRESSWIDTH(4), .CFG_LENGTHWIDTH(2)) h0(`HS(0));
always @(posedge clk) begin gq <= game[ra0[7:0]]; if (w0) game[ra0[7:0]] <= g0; if (u0) reqs = reqs + 1; end
always @(negedge clk) if (hon) begin
	if ({w1, p1, u1, ri1, wi1, cf1} !== {w0, p0, u0, ri0, wi0, cf0}) fail("hiscore, a control output");
	if (ra1 !== ra0) fail("hiscore, ram_address");
	if (w0 && g1 !== g0) fail("hiscore, data_to_ram");
	if (up && t1 !== t0) fail("hiscore, data_to_hps");
end
// registers without a value in the text start at 0 in the device, on both boards
initial begin h1.pause_cpu = 0; h0.pause_cpu = 0; h1.ram_write = 0; h0.ram_write = 0; h1.ioctl_upload_req = 0; h0.ioctl_upload_req = 0; end
reg [7:0] f [0:63];
task put(input [7:0] idx, input integer n); begin
	@(negedge clk); ix = idx; dl = 1; repeat (4) @(negedge clk);
	for (k = 0; k < n; k = k + 1) begin ad = k; hd = f[k]; wr = 1; @(negedge clk); wr = 0; repeat (3) @(negedge clk); end
	dl = 0; repeat (4) @(negedge clk);
end endtask
initial begin
	for (i = 0; i < 32; i = i + 1) begin @(negedge clk); aa = i; ab = i + 1; wa = 1; da = i * 7; end
	@(negedge clk); wa = 0; @(negedge clk); @(negedge clk); don = 1; repeat (100000) @(negedge clk); don = 0;
	$display("dpram_hs: %0d reads of a word the other port writes, %0d others", hits, plain);
	srst = 0; for (i = 0; i < 32768; i = i + 1) begin @(negedge clk); sw = 1; sa = i; sd = $random(s); sr = 0; end
	@(negedge clk); sw = 0; ss = 1; @(negedge clk); ss = 0; repeat (33000) @(negedge clk);
	son = 1; repeat (4) begin ss = 1; @(negedge clk); ss = 0; repeat (40000) @(negedge clk); end son = 0;
	$display("suna8_sprite_ram: %0d writes to the word the copy reads", cols);
	// two entries, 9 and 5 bytes; the game has the first and last bytes in place
	for (i = 0; i < 256; i = i + 1) game[i] = 0;
	{f[0],f[1],f[2],f[3],f[4],f[5],f[6],f[7],f[8],f[9],f[10],f[11],f[12],f[13],f[14],f[15]} = {32'd20, 16'd20, 16'd2, 16'd2, 16'd1, 16'd4, 8'd4, 8'd0};
	{f[16],f[17],f[18],f[19],f[20],f[21],f[22],f[23]} = {32'hD110, 16'd9, 8'h31, 8'h39};
	{f[24],f[25],f[26],f[27],f[28],f[29],f[30],f[31]} = {32'hD140, 16'd5, 8'h41, 8'h45};
	hon = 1; put(3, 32);
	for (i = 0; i < 14; i = i + 1) f[i] = 8'h50 + i;
	f[0] = 8'h31; f[8] = 8'h39; f[9] = 8'h41; f[13] = 8'h45; put(4, 14);
	hr = 0; repeat (200) @(negedge clk);
	game[8'h10] = 8'h31; game[8'h18] = 8'h39; game[8'h40] = 8'h41; game[8'h44] = 8'h45;
	repeat (3000) @(negedge clk);
	for (i = 0; i < 9; i = i + 1) if (game[8'h10 + i] !== f[i]) fail("hiscore, the first entry in the game");
	for (i = 0; i < 5; i = i + 1) if (game[8'h40 + i] !== f[9 + i]) fail("hiscore, the second entry in the game");
	game[8'h12] = 8'h99; game[8'h42] = 8'h77;                 // a new score, then the OSD opens
	osd = 1; repeat (2000) @(negedge clk); osd = 0;
	if (reqs == 0) fail("hiscore, no request to save");
	ix = 4; up = 1;
	for (i = 0; i < 14; i = i + 1) begin
		ad = i; repeat (6) @(negedge clk);
		if (t1 !== game[i < 9 ? 8'h10 + i : 8'h40 + i - 9]) fail("hiscore, a byte sent to be saved");
	end
	up = 0; repeat (20) @(negedge clk);
	if (wrong == 0 && hits > 1000 && cols > 100) $display("PASS suna8_ram"); else $display("FAIL suna8_ram: %0d wrong", wrong);
	$finish;
end
endmodule
