// SPDX-License-Identifier: GPL-3.0-or-later
// For tb/de25/c16_text.sh: the TED or both SIDs on fixed traffic, a hash of every output printed at intervals. The same
// lines must come from upstream's text and from the DE25 build's. The TED also counts the clocks a line is not blanked.
`timescale 1ns/1ps
module tb;
reg clk = 0; always #17 clk = ~clk;
reg [63:0] h = 64'h123456789;
integer n = 0;
`ifdef TB_TED
reg reset = 1, rw = 1, wide = 0, writing = 0;
reg [15:0] wa; reg [7:0] wd;
wire [15:0] ao; wire [7:0] dout; wire [6:0] color;
wire [15:0] ain = writing ? wa : ao;
wire hsync, vsync, hblank, vblank, csync, irq, ba, mux, ras, cas, cs0, cs1, aec, ce, pal, cpuen;
wire signed [15:0] digi;
ted ted(.clk(clk), .reset(reset), .addr_in(ain), .addr_out(ao), .data_in(writing ? wd : ao[7:0] ^ {ao[10:8], ao[15:11]}), .data_out(dout),
	.rw(rw), .cpuclk(), .color(color), .csync(csync), .irq(irq), .ba(ba), .mux(mux), .ras(ras), .cas(cas), .cs0(cs0), .cs1(cs1),
	.hblank(hblank), .vblank_out(vblank), .wide(wide), .ce_pix(ce), .aec(aec), .snd(), .digi_sound(digi), .k(8'hff), .tvmode(2'b01),
	.cpuenable(cpuen), .pal(pal), .hsync(hsync), .vsync(vsync));
task put(input [15:0] a, input [7:0] d); begin
	@(posedge clk); #1 wa = a; wd = d; writing = 1; rw = 0; repeat (64) @(posedge clk); #1 writing = 0; rw = 1; repeat (64) @(posedge clk);
end endtask
integer vis = 0, line = 0, w; reg hb = 0;
always @(posedge clk) begin
	h <= {h[62:0], h[63] ^ h[3]} ^ {color, hsync, vsync, vblank, csync, irq, ba, mux, ras, cas, cs0, cs1, aec, ce, dout, digi, wide & hblank};
	n <= n + 1; hb <= hblank;
	if (~hblank) vis <= vis + 1;
	if (hb & ~hblank) begin line <= vis; vis <= 1; end
end
initial begin
	repeat (200) @(posedge clk); #1 reset = 0;
	put(16'hff06, 8'h1b); put(16'hff07, 8'h08); put(16'hff0e, 8'h40); put(16'hff0f, 8'h80); put(16'hff12, 8'h02); put(16'hff13, 8'hd0);
	put(16'hff14, 8'h08); put(16'hff15, 8'h71); put(16'hff19, 8'hee); put(16'hff11, 8'h37);
	for (w = 0; w < 2; w = w + 1) begin
		wide = w; repeat (1824 * 312) @(posedge clk);
		repeat (4) begin repeat (1824 * 312 / 4) @(posedge clk); $display("wide %0d hash %h", w, h); end
		$display("wide %0d visible %0d", w, line);
	end
	$finish;
end
`else
reg reset = 1, we = 0; reg [1:0] cs = 0, mode = 0; reg [3:0] cfg = 4'b1000; reg [4:0] addr = 0; reg [7:0] din = 0; wire [7:0] dout;
reg [12:0] off = 0; wire [17:0] al, ar; reg ld = 0; reg [11:0] la = 0; reg [15:0] ldd = 0; reg [31:0] r = 32'h1badcafe; reg [4:0] div = 0;
sid_top sid(.reset(reset), .clk(clk), .ce_1m(div == 0), .cs(cs), .we(we), .addr(addr), .data_in(din), .data_out(dout),
	.fc_offset_l(off), .pot_x_l(8'd0), .pot_y_l(8'd0), .ext_in_l(18'd0), .audio_l(al), .fc_offset_r(off), .pot_x_r(8'd0), .pot_y_r(8'd0),
	.ext_in_r(18'h20000), .audio_r(ar), .filter_en(2'b11), .mode(mode), .cfg(cfg), .ld_clk(clk), .ld_addr(la), .ld_data(ldd), .ld_wr(ld));
always @(posedge clk) begin
	r <= {r[30:0], r[31] ^ r[21] ^ r[1] ^ r[0]}; div <= div == 27 ? 5'd0 : div + 5'd1; n <= n + 1;
	reset <= n < 100; cs <= 0; we <= 0; ld <= 0;
	// a register write or read about every 500 clocks; control registers keep their gate on half the time
	if (r[8:0] == 9'h155) begin cs <= r[10:9] | 2'b01; we <= r[14:11] != 0; addr <= r[19:15]; din <= r[27:20]; end
	if (n == 100000) mode <= 2'b10;
	if (n == 1000000) mode <= 2'b11;
	if (n == 2000000) begin mode <= 2'b00; off <= 13'h600; end
	if (n == 2500000) off <= 0;
	if (n >= 50000 && n < 53072) begin ld <= 1; la <= n - 50000; ldd <= {r[15:0]} & 16'h7fff; end
	if (n > 200) h <= {h[62:0], h[63] ^ h[3]} ^ {al, ar, dout};
	if (n % 100000 == 99999) $display("%0d hash %h left %h right %h", n, h, al, ar);
	if (n == 4000000) $finish;
end
`endif
endmodule
