// SPDX-License-Identifier: GPL-3.0-or-later
// The whole FDHD drive path (rtl/fdhd_cell_drive.sv) as the DE25-Nano builds it beside upstream's text (modules o_*, made
// by mac_fdhd.sh), on the same pins: builds, play, sectors written back, seeks. Every output is compared on every clock.
// CFG 0: a 1.44 MB MFM image, 1: an 800K GCR image, 2: a small MOOF image.
`timescale 1ns/1ps

module tb;
parameter CFG = 0;
parameter SEED = 1;
integer rs = SEED;
reg clk = 0; always #16 clk = ~clk;
reg [1:0] bp = 0, cyc = 0;
always @(posedge clk) begin bp <= #1 bp + 1'd1; if(&bp) cyc <= #1 cyc + 1'd1; end
wire c16 = !bp[0], cep = bp == 3, cen = bp == 1;

reg reset_n = 0, loaded = 0, enbl_n = 1, sel = 0, wrreq_n = 1, wrdata = 0;
reg [3:0] ph = 4'b0100;
wire mfm = CFG == 0, moof = CFG == 2;
wire [22:0] mbytes = moof ? 23'd131072 : 23'd0, mper = moof ? 23'd320000 : 23'd0;
wire        slot = cyc == 2;

localparam NB = 1474560;
reg [7:0] img [0:NB-1];

wire [1:0]  sense, eject, motor, wr, cdone;
wire [21:0] ra [0:1], wa [0:1], ca [0:1];
wire [15:0] wd [0:1];
reg  [1:0]  wack = 0;
reg  [5:0]  wt0 = 0, wt1 = 0;
always @(posedge clk) begin
	// the write port: a level acknowledge some clocks after the request, held until it drops
	wt0 <= #1 wr[0] ? (&wt0 ? wt0 : wt0 + 1'd1) : 6'd0; wack[0] <= #1 wr[0] && wt0 > 20;
	wt1 <= #1 wr[1] ? (&wt1 ? wt1 : wt1 + 1'd1) : 6'd0; wack[1] <= #1 wr[1] && wt1 > 20;
end

`define PINS(i) .clk(clk), .reset_n(reset_n), .c16_en(c16), .cep(cep), .cen(cen), .enbl_n(enbl_n), .sel(sel), \
	.superdrive(1'b1), .ph(ph), .disk_in(loaded), .image_loaded(loaded), .img_ds(1'b1), .img_800k(CFG == 1), .img_tags(1'b0), \
	.img_mfm(mfm), .img_hd(mfm), .wprot(1'b0), .moof_bytes(mbytes), .moof_period(mper), .wrreq_n(wrreq_n), .wrdata(wrdata), \
	.sense(sense[i]), .eject(eject[i]), .motor(motor[i]), .read_addr(ra[i]), .read_ack(slot), \
	.read_data(ra[i] < NB ? img[ra[i]] : 8'h00), .write_addr(wa[i]), .write_data(wd[i]), .write_req(wr[i]), .write_ack(wack[i]), \
	.commit_done(cdone[i]), .commit_addr(ca[i]), .commit_ready(1'b1)
fdhd_cell_drive   n (`PINS(0));
o_fdhd_cell_drive o (`PINS(1));

integer bad = 0, words = 0, commits = 0, pulses = 0, i, k, j, c;
reg s_q = 1;
always @(posedge clk) if(reset_n) begin
	if({sense[0], eject[0], motor[0], wr[0], cdone[0], ra[0]} !== {sense[1], eject[1], motor[1], wr[1], cdone[1], ra[1]} ||
	   (wr[1] && {wa[0], wd[0]} !== {wa[1], wd[1]}) || (cdone[1] && ca[0] !== ca[1])) begin
		bad = bad + 1;
		if(bad < 10) $display("differs at %0t: sense %b addr %h %h wr %b %h:%h %h:%h", $time, sense, ra[0], ra[1], wr, wa[0], wd[0], wa[1], wd[1]);
	end
	if(wr[1] && wack[1] && wt1 == 22) words = words + 1;
	if(cdone[1]) commits = commits + 1;
	if(s_q && !sense[1]) pulses = pulses + 1;
	s_q <= sense[1];
end

function integer rnd(input integer m); rnd = $unsigned($random(rs)) % m; endfunction

// {SEL, CA1, CA0} and CA2, then LSTRB
task cmd(input [2:0] r, input v); begin
	@(posedge clk); #1 sel = r[2]; ph = {1'b0, v, r[1:0]};
	repeat(8) @(posedge clk); #1 ph[3] = 1;
	repeat(8) @(posedge clk); #1 ph[3] = 0;
	repeat(8) @(posedge clk); #1 ph = 4'b0100;
	n.drive.spin = 0; o.drive.spin = 0;            // the mechanism's waits are the same text on both sides: skipped
	n.drive.settle = 0; o.drive.settle = 0;
end endtask
task ready; begin
	k = 0;
	while(!(o.trk_valid && o.trk_cyl == o.cyl && n.trk_valid) && k < 40000000) begin @(posedge clk); k = k + 1; end
	if(k == 40000000) begin $display("FAIL: no track"); $finish; end
end endtask

// writes back what the track holds from the head on, as the SWIM would: a transition for each 1, so the sectors are good
real cell_ns; integer p0;
task write_back(input integer cells); reg b; begin
	cell_ns = 32.0 * (mfm ? 31.3344 : 64.0);
	@(posedge clk); #1 wrreq_n = 0;
	@(posedge clk); @(posedge clk); #1 p0 = o.drive.wcur;
	for(j = 0; j < cells; j = j + 1) begin
		b = moof && rnd(4) == 0 ? $random(rs) :
		    o.encoder.tbuf[(moof ? (o.encoder.moof_side ? 262144 : 0) : (sel ? 200000 : 0)) + ((p0 + 1 + j) % o.drive.cells)];
		#(cell_ns) if(b) wrdata = ~wrdata;
	end
	#(cell_ns * 0.7) wrreq_n = 1;
end endtask

initial begin
	for(i = 0; i < NB; i = i + 1) img[i] = $random(rs);
	for(i = 0; i < 524288; i = i + 1) o.encoder.tbuf[i] = 0;
	for(i = 0; i < 65536; i = i + 1) n.encoder.tbuf.ram.mem[i] = 0;
	if(moof) begin
		for(i = 0; i < 160; i = i + 1) img[88 + i] = (i < 8) ? i : 8'hFF;
		for(i = 0; i < 8; i = i + 1) begin             // first block, blocks, bits; all little-endian
			c = 40000 + 1003 * i; j = 3 + 16 * i;
			{img[257+8*i], img[256+8*i]} = j[15:0]; {img[259+8*i], img[258+8*i]} = 16'd16;
			{img[263+8*i], img[262+8*i], img[261+8*i], img[260+8*i]} = c;
		end
	end
	repeat(20) @(posedge clk); #1 reset_n = 1; repeat(20) @(posedge clk); #1 loaded = 1; enbl_n = 0;
	repeat(20) @(posedge clk);
	if(mfm) cmd(3'b101, 0);
	cmd(3'b010, 0);
	cmd(3'b000, 0);
	for(i = 0; i < 4; i = i + 1) begin
		ready;
		#1 sel = i[0];
		repeat(300000) @(posedge clk);
		#1 sel = ~sel; repeat(100000) @(posedge clk);
		write_back(mfm ? 26000 : 14000);
		repeat(200) @(posedge clk);
		if(i == 2) begin #1 sel = ~sel; end
		repeat(600000) @(posedge clk);
		if(i < 3) begin cmd(3'b001, 0); repeat(4000) @(posedge clk); end
	end
	$display("CFG %0d: words written %0d, commits %0d, read pulses %0d, clocks that differ %0d, overflow %b", CFG, words, commits,
		pulses, bad, n.encoder.tbuf.overflow);
	if(bad == 0 && words > 500 && commits > 2 && pulses > 5000 && !n.encoder.tbuf.overflow) $display("PASS"); else $display("FAIL");
	$finish(0);
end
endmodule
