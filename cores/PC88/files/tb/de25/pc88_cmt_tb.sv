// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/cmt_file.sv with and without MISTER_DE25 (the second renamed cmt_file_up by pc88_ram.sh) in lock step: random mounts,
// resets, stops and acknowledgements; every output equal, and dout wherever dout_valid is up.
`timescale 1ns/1ps
module pc88_cmt_tb;
reg clk = 0, rst_n = 0, run = 1, mounted = 0, ack = 0, wr = 0, dack = 0;
reg [63:0] size = 0;
reg  [8:0] ba = 0;
reg  [7:0] bd = 0;
wire [31:0] lba [0:1];
wire  [7:0] q   [0:1];
wire  [4:0] f   [0:1];
always #5 clk = ~clk;
cmt_file    a (.clk(clk), .rst_n(rst_n), .run(run), .mounted(mounted), .img_size(size), .sd_lba(lba[0]), .sd_rd(f[0][0]), .sd_ack(ack),
	.sd_buff_addr(ba), .sd_buff_dout(bd), .sd_buff_wr(wr), .dout(q[0]), .dout_valid(f[0][1]), .dout_ack(dack), .eof(f[0][2]),
	.no_file(f[0][3]), .mnt_apply(f[0][4]));
cmt_file_up b (.clk(clk), .rst_n(rst_n), .run(run), .mounted(mounted), .img_size(size), .sd_lba(lba[1]), .sd_rd(f[1][0]), .sd_ack(ack),
	.sd_buff_addr(ba), .sd_buff_dout(bd), .sd_buff_wr(wr), .dout(q[1]), .dout_valid(f[1][1]), .dout_ack(dack), .eof(f[1][2]),
	.no_file(f[1][3]), .mnt_apply(f[1][4]));
integer bad = 0, bytes = 0, mounts = 0, i;
always @(negedge clk) if (rst_n) begin
	if (f[0] !== f[1] || lba[0] !== lba[1] || (f[1][1] && q[0] !== q[1])) begin
		bad = bad + 1; if (bad < 10) $display("differs at %0t: %b %b, dout %h %h", $time, f[0], f[1], q[0], q[1]);
	end
	if (f[1][1] && dack) bytes = bytes + 1;
end
// the host: a block for each request
always begin
	@(posedge clk); #1;
	if (f[1][0] && !ack) begin
		repeat ($urandom_range(1, 20)) @(posedge clk); #1 ack = 1;
		for (i = 0; i < 512; i = i + 1) begin
			ba = i[8:0]; bd = $urandom; wr = 1; @(posedge clk); #1 wr = 0;
			repeat ($urandom_range(0, 2)) @(posedge clk); #1;
		end
		ack = 0;
	end
end
always begin @(posedge clk); #1 dack = ($urandom_range(0, 3) == 0); run = ($urandom_range(0, 200) == 0) ? ~run : run; if ($urandom_range(0, 50) == 0) run = 1; end
initial begin
	repeat (4) @(posedge clk); #1 rst_n = 1;
	repeat (60) begin
		repeat ($urandom_range(1, 12000)) @(posedge clk);
		#1 size = $urandom_range(0, 9) ? $urandom_range(1, 3000) : $urandom_range(0, 2) * 512; mounted = 1; mounts = mounts + 1;
		@(posedge clk); #1 mounted = 0; size = 0;
		if ($urandom_range(0, 5) == 0) begin repeat (3000) @(posedge clk); #1 rst_n = 0; repeat (3) @(posedge clk); #1 rst_n = 1; end
	end
	$display("%0d mounts, %0d bytes, %0d differences", mounts, bytes, bad);
	$display("%s", bad == 0 && bytes > 5000 ? "PASS" : "FAIL"); $finish;
end
endmodule
