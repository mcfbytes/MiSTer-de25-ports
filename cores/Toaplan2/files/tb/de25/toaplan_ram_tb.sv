// SPDX-License-Identifier: GPL-3.0-or-later
// The core's block RAMs in this board's text beside the DE10 text (upstream's own behavioural arm; its modules end in _up here), random
// traffic on both ports with many meetings at one address. a5_tdp is replaced by one that answers a meeting with inverted bits.
`timescale 1ns/1ps
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (
	input wire clock, input wire [ABITS-1:0] address_a, address_b, input wire [BYTES*BSIZE-1:0] data_a, data_b, input wire wren_a, wren_b,
	input wire [BYTES-1:0] byteena_a, byteena_b, output reg [BYTES*BSIZE-1:0] q_a, q_b);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1]; int both = 0;
initial for (int i = 0; i < 2**ABITS; i++) mem[i] = 0;
wire wa = wren_a & byteena_a[0], wb = wren_b & byteena_b[0], meet = address_a == address_b;
always @(posedge clock) begin
	q_a <= wa ? data_a : (wb & meet) ? ~mem[address_a] : mem[address_a];
	q_b <= wb ? data_b : (wa & meet) ? ~mem[address_b] : mem[address_b];
	if (wa & wb & meet) both++;
	if (wa) mem[address_a] <= data_a;
	if (wb) mem[address_b] <= data_b;
end
endmodule
module toaplan_ram_tb;
reg clk = 0; always #5 clk = ~clk;
int unsigned x = 32'h1234567, n = 0, bad = 0, meets = 0, waits = 0, nsv = 0;
function automatic int unsigned rnd(); x ^= x << 13; x ^= x >> 17; x ^= x << 5; return x; endfunction
// the work RAM: a request stands until it is taken, as the score walk and the state service hold it
reg rst = 1, ce = 0, cw = 0, sr = 0, sw = 0, own = 0; reg [14:0] ca = 0, sa = 0; reg [15:0] cd = 0, sd = 0; reg [1:0] cl = 0, sl = 0;
wire [15:0] cq, cqu, sq, squ; wire rdy, rdyu, dn, dnu;
toaplan_work_ram    w (.clk(clk), .rst(rst), .cpu_en(ce), .cpu_write(cw), .cpu_addr(ca), .cpu_data(cd), .cpu_lanes(cl), .cpu_q(cq),
	.service_req(sr), .service_write(sw), .service_owns(own), .service_addr(sa), .service_data(sd), .service_lanes(sl), .service_ready(rdy), .service_done(dn), .service_q(sq));
toaplan_work_ram_up wu(.clk(clk), .rst(rst), .cpu_en(ce), .cpu_write(cw), .cpu_addr(ca), .cpu_data(cd), .cpu_lanes(cl), .cpu_q(cqu),
	.service_req(sr & rdy), .service_write(sw), .service_owns(own), .service_addr(sa), .service_data(sd), .service_lanes(sl), .service_ready(rdyu), .service_done(dnu), .service_q(squ));
// the text RAM
reg te = 0, tv = 0; reg [7:0] ta = 0, tb = 0; reg [15:0] td = 0; reg [1:0] tl = 0; wire [15:0] tq, tqu, vq, vqu;
toaplan_text_ram    #(.AW(8)) t (.clk(clk), .cpu_en(te), .video_en(tv), .cpu_addr(ta), .video_addr(tb), .cpu_data(td), .cpu_lanes(tl), .cpu_q(tq), .video_q(vq));
toaplan_text_ram_up #(.AW(8)) tu(.clk(clk), .cpu_en(te), .video_en(tv), .cpu_addr(ta), .video_addr(tb), .cpu_data(td), .cpu_lanes(tl), .cpu_q(tqu), .video_q(vqu));
`ifdef TP_V25
reg pe = 0, pw = 0, pr = 0; reg [10:0] pa = 0, pb = 0; reg [15:0] pd = 0; reg [1:0] pl = 0; wire [15:0] pq, pqu, xq, xqu;
toaplan_palette_ram    p (.clk(clk), .en(pe), .wr(pw), .addr(pa), .lanes(pl), .data(pd), .q(pq), .pixel_read(pr), .pixel_addr(pb), .pixel_q(xq));
toaplan_palette_ram_up pu(.clk(clk), .en(pe), .wr(pw), .addr(pa), .lanes(pl), .data(pd), .q(pqu), .pixel_read(pr), .pixel_addr(pb), .pixel_q(xqu));
reg mr = 0, mw = 0, se = 0, sx = 0; reg [14:0] ma = 0, sb = 0; reg [7:0] md = 0, sc = 0; wire [7:0] mq, mqu, zq, zqu;
toaplan_shared_ram    s (.clk(clk), .main_read(mr), .main_write(mw), .main_addr(ma), .main_data(md), .main_q(mq), .sound_en(se), .sound_write(sx), .sound_addr(sb), .sound_wdata(sc), .sound_rdata(zq));
toaplan_shared_ram_up su(.clk(clk), .main_read(mr), .main_write(mw), .main_addr(ma), .main_data(md), .main_q(mqu), .sound_en(se), .sound_write(sx), .sound_addr(sb), .sound_wdata(sc), .sound_rdata(zqu));
`endif
task automatic cmp(input string s, input logic [15:0] a, input logic [15:0] b); if (a !== b) begin bad++; if (bad < 6) $display("%s: %h, not %h, at %0d", s, a, b, n); end endtask
always @(negedge clk) begin int unsigned r, q;
	n++; if (n == 4) rst = 0;
	if (n > 8) begin
		cmp("work, CPU", cq, cqu); cmp("work, service", sq, squ); if (dn !== dnu) begin bad++; if (bad < 6) $display("service_done"); end
		cmp("text, CPU", tq, tqu); cmp("text, video", vq, vqu);
`ifdef TP_V25
		cmp("palette, CPU", pq, pqu); cmp("palette, pixel", xq, xqu); cmp("shared, 68000", 16'(mq), 16'(mqu)); cmp("shared, V25", 16'(zq), 16'(zqu));
`endif
	end
	r = rnd(); q = rnd();
	// the state service owns the RAM only while the CPU is stopped
	if (n % 4096 == 0) own = 1; if (n % 4096 == 700) own = 0;
	ce = !own & r[0]; cw = r[1]; ca = {r[4] ? 9'd0 : r[18:10], r[24:19]}; cd = 16'(q); cl = r[26:25];
	if (!sr) begin sr = r[2]; sw = own & r[3]; sa = {q[4] ? 9'd0 : q[18:10], q[24:19]}; sd = 16'(r >> 3); sl = q[26:25]; if (sr) nsv++; end
	#1 if (sr && !rdy) waits++; if (ce && cw && sr && !sw && ca == sa) meets++;
	te = r[5]; ta = {4'd0, r[30:27]}; tl = q[1:0]; td = 16'(q >> 7); tv = q[2]; tb = {4'd0, q[30:27]};
`ifdef TP_V25
	pe = r[6]; pw = q[3]; pa = {7'd0, r[30:27]}; pl = q[1:0]; pd = 16'(q >> 9); pr = q[5]; pb = {7'd0, q[30:27]};
	mw = r[7]; mr = !mw & r[8]; ma = {11'd0, r[22:19]}; md = q[7:0]; se = r[9]; sx = q[8]; sb = {11'd0, q[22:19]}; sc = q[15:8];
	if (ma == sb && (mw || (se && sx))) se = 0;                 // a meeting there is undefined on the DE10 as well
`endif
end
always @(posedge clk) begin reg took; took = sr & rdy; #1 if (took) sr = 0; end
initial begin #4000000;
	$display("INFO %0d clocks, %0d service requests, %0d clocks of waiting, %0d meetings on a written word", n, nsv, waits, meets);
	$display("%s toaplan_ram: %0d words differ", bad == 0 && meets > 100 && waits > 100 ? "PASS" : "FAIL", bad); $finish; end
endmodule
