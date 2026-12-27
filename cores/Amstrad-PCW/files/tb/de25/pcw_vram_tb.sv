// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dpram.sv under MISTER_DE25 against upstream's text (dpram_up, made by tb/de25/pcw_vram.sh): port B writes and reads
// at random, often at port A's address; port A's address moves on one clock in four, as video_controller.sv moves it, and
// its byte is compared where the picture takes it. The RAM is pcw_ram_model.sv.
`timescale 1ns/1ps
module pcw_vram_tb;
localparam AW = 4;
reg clk = 0; always #7 clk = ~clk;
reg [1:0] div = 0; always @(posedge clk) div <= div + 1'd1;
wire ce_pix = div == 0;
reg [AW-1:0] aa = 0, ab = 0; reg [7:0] db = 0; reg wb = 0;
wire [7:0] qa, qb, ua, ub;
dpram    #(.DATA(8), .ADDR(AW)) dut(.a_clk(clk), .a_wr(1'b0), .a_addr(aa), .a_din(8'd0), .a_dout(qa), .b_clk(clk), .b_wr(wb), .b_addr(ab), .b_din(db), .b_dout(qb));
dpram_up #(.DATA(8), .ADDR(AW)) up (.a_clk(clk), .a_wr(1'b0), .a_addr(aa), .a_din(8'd0), .a_dout(ua), .b_clk(clk), .b_wr(wb), .b_addr(ab), .b_din(db), .b_dout(ub));
integer i, bad = 0, n = 0, hits = 0;
initial for (i = 0; i < 2**AW; i = i + 1) begin dut.ram.mem[i] = 8'(i * 37); up.mem[i] = 8'(i * 37); end
always @(posedge clk) begin
	if (ce_pix) aa <= AW'($random);
	ab <= ($random % 2 == 0) ? aa : AW'($random); wb <= $random % 3 != 0; db <= 8'($random);
	if (n > 8) begin
		if (ce_pix && qa !== ua) begin bad = bad + 1; if (bad < 8) $display("BENCH port A %h, upstream %h", qa, ua); end
		if (qb !== ub) begin bad = bad + 1; if (bad < 8) $display("BENCH port B %h, upstream %h", qb, ub); end
		if (ce_pix && dut.hit_d) hits = hits + 1;
	end
	n = n + 1;
	if (n == 400000) begin
		if (bad == 0 && hits > 1000) $display("PASS pcw_vram: %0d clocks, %0d samples in the clock after a write to their byte", n, hits);
		else $display("FAIL pcw_vram: %0d bad, %0d hits", bad, hits);
		$finish;
	end
end
endmodule
