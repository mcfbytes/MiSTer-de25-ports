// SPDX-License-Identifier: GPL-3.0-or-later
// emu itself (GameAndWatch.sv) with a made-up package: loaded at a chosen spacing of words, shown in both video modes, an
// overflow of the packet FIFO, an old package without 360x240 artwork, RESET. Every pixel that leaves emu is compared.
`timescale 1fs/1fs
module gnw_core_tb;
int GAP = 7, SHORT = 0;
bit clk = 0, clk_ph = 0, clk54 = 0, clk50 = 0;
always #5085421 clk = ~clk;                                    // 98.3203 MHz
always @(clk) clk_ph <= #5085000 clk;
always #9259259 clk54 = ~clk54;
always #10000000 clk50 = ~clk50;
logic reset = 1;

wire vclk, ce, vs, hs, de;
wire [7:0] r, g, b;
wire [12:0] sa; wire [1:0] sba; wire [15:0] sdq; wire sclk, dqml, dqmh, ncs, ncas, nras, nwe;
wire [383:0] hbus;
emu dut(.CLK_50M(clk50), .PLL_REFCLK(clk50), .PLL_REFRST(1'b0), .PLL_UPCLK(clk50), .PLL_UPLOCKED(1'b1), .RESET(reset), .HPS_BUS(hbus),
	.CLK_VIDEO(vclk), .CE_PIXEL(ce), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .OSD_STATUS(1'b0),
	.SDRAM_CLK(sclk), .SDRAM_A(sa), .SDRAM_BA(sba), .SDRAM_DQ(sdq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs),
	.SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nWE(nwe));

// ---- the chip, by its commands only (gnw_sdram.sh judges the timing): CL2, full page.
// A word reaches the core 9 ns after its edge (tAC and the way back): with none, the core would capture the word after it.
logic [15:0] mem [2**21];
logic [12:0] row; logic [9:0] col; logic burst = 0, p_v = 0, q_v = 0; logic [15:0] p_d, q_d;
assign sdq = q_v ? q_d : 16'hzzzz;
always @(posedge sclk) begin
	automatic logic v = burst; automatic logic [9:0] c = col;
	if (!ncs) case ({nras, ncas, nwe})
		3'b011: row <= sa;
		3'b101: begin v = 1; c = sa[9:0]; end
		3'b100: begin mem[21'({sba, row, sa[9:0]})] <= sdq; v = 0; end
		3'b010: v = 0;
		default: ;
	endcase
	burst <= v; col <= c + 10'd1;
	p_v <= v; p_d <= mem[21'({sba, row, c})];
	q_v <= #9000000 p_v; q_d <= #9000000 p_d;
end

// ---- the package
localparam int W_IMG = 'h80, W_MASK = 'h17bb80, W_CIMG = 'h19b280, W_CMASK = 'h219b80, W_END = 'h221560;
logic [7:0] pkg [2*W_END];
function automatic logic [15:0] art(input int i);              // word i of the 720x720 artwork, or of the other at 'h400000
	logic [31:0] h;
	h = i * 32'h9E3779B1; h ^= h >> 15; h *= 32'h85EBCA77; return h[31:16];
endfunction
function automatic logic [31:0] runs(input int y, input int k, input int w);   // three runs a line: {start, length}
	int s, l;
	s = k == 0 ? y % 17 : k == 1 ? w/3 + y % 31 : w*2/3 + y % 13;
	l = k == 0 ? 5 + y % 60 : k == 1 ? 1 + y % 40 : w - s - (y % 3 == 0 ? 0 : 8);
	return {s[15:0], l[15:0]};
endfunction
function automatic bit lit(input int px, input int py, input int w);
	logic [31:0] q;
	for (int k = 0; k < 3; k++) begin
		q = runs(py, k, w);
		if (px >= int'(q[31:16]) && px < int'(q[31:16]) + int'(q[15:0])) return 1;
	end
	return 0;
endfunction
task automatic mask(input int at, input int w, input int h);
	int a; logic [31:0] q; logic [39:0] e;
	a = at;
	for (int l = 0; l < h; l++) for (int k = 0; k < 3; k++) begin
		q = runs(l, k, w);
		e = {q[9:0], l[9:0], q[25:16], 10'(l * 3 + k)};
		for (int i = 0; i < 5; i++) begin pkg[a] = e[8*i +: 8]; a++; end
	end
endtask
task automatic desc(input int at, input logic [127:0] d);
	for (int i = 0; i < 16; i++) pkg[at + i] = d[8*i +: 8];
endtask
task automatic words(input int at, input int from, input int n);
	logic [15:0] w;
	for (int i = 0; i < n; i++) begin w = art(from + i); pkg[2*(at+i)] = w[7:0]; pkg[2*(at+i)+1] = w[15:8]; end
endtask
task automatic build(input bit v2);
	foreach (pkg[i]) pkg[i] = 0;
	pkg[0] = v2 ? 2 : 1; pkg[3] = 8'hD0; pkg[4] = 8'h02; pkg[5] = 8'h2D;
	for (int i = 8; i < 44; i++) pkg[i] = 8'h7F;
	words(W_IMG, 0, 720*720*3);
	mask(2*W_MASK, 720, 720);
	if (v2) begin
		pkg['h30] = 8'h98; pkg['h31] = "G"; pkg['h32] = "N"; pkg['h33] = "W"; pkg['h34] = "X"; pkg['h35] = 1; pkg['h36] = 'h10; pkg['h37] = 2;
		desc('h40, {16'd240, 16'd360, 32'h0007e900, 32'h00336500, 8'h00, 8'h01, 8'h01, 8'h10});
		desc('h50, {16'd240, 16'd360, 32'd3605, 32'h00433700, 8'h00, 8'h01, 8'h02, 8'h11});
		words(W_CIMG, 'h400000, 360*240*3);
		mask(2*W_CMASK, 360, 240);
	end
endtask
int stalls = 0;
task automatic load(input bit v2);
	build(v2);
	@(posedge clk) #1 dut.hps_io.download = 1;
	repeat (20) @(posedge clk);
	for (int i = 0; i < (v2 ? W_END : W_CIMG); i++) begin
		if (SHORT != 0 && i == W_CIMG + SHORT) i++;              // a word lost on the way
		#1 dut.hps_io.addr = 27'(2 * i); dut.hps_io.dout = {pkg[2*i+1], pkg[2*i]}; dut.hps_io.wr = 1;
		@(posedge clk) #1 dut.hps_io.wr = 0;
		repeat (GAP - 1) @(posedge clk);
		while (dut.hps_io.ioctl_wait) begin stalls++; @(posedge clk); end
	end
	repeat (20) @(posedge clk);
	#1 dut.hps_io.download = 0;
endtask

// ---- the picture: every CE pixel; a frame counts if the transport ran through all of it
int x = 0, y = 0, frames = 0, wrong = 0, lits = 0, good = 0, odd = 0, faults = 0, shown = 0;
longint t54 = 0, t_vs = 0, len = 0;
bit whole = 0, crt = 0, native_art = 1, vs_d = 0, f_d = 0, judge = 0;
function automatic logic [7:0] by255(input logic [7:0] v);     // alpha_blend at alpha 0 or 255
	logic [15:0] p;
	p = v * 16'd255; return p[15:8];
endfunction
function automatic logic [23:0] want(input int px, input int py);
	int i; bit on; logic [15:0] a, c, d;
	if (crt && !native_art) begin i = (py*3*720 + 2*(px-1))*3; on = lit(2*px, 3*py, 720); end
	else begin i = (py*(crt ? 360 : 720) + px - 1)*3 + (crt ? 'h400000 : 0); on = lit(px, py, crt ? 360 : 720); end
	if (px == 0) return 0;                                       // the DE10's too: de25/NOTES.md, image_fifo
	a = art(i); c = art(i+1); d = art(i+2);
	return on ? {by255(a[15:8]), by255(c[15:8]), by255(d[15:8])} : {by255(a[7:0]), by255(c[7:0]), by255(d[7:0])};
endfunction
always @(posedge vclk) begin
	t54++;
	if (!dut.transport_running) whole = 0;
	if (dut.transport_fault && !f_d) faults++;
	f_d = dut.transport_fault;
	if (ce) begin
		if (de) begin
			if (whole && judge) begin
				if (lit(x, y, crt ? 360 : 720)) lits++;
				if ({r, g, b} !== want(x, y)) begin
					wrong++;
					if (shown < 12) begin shown++; $display("  crt %0d frame %0d pixel %0d,%0d: %h, want %h", crt, frames, x, y, {r, g, b}, want(x, y)); end
				end
			end
			x++;
		end else if (x != 0) begin
			if (x != (crt ? 360 : 720)) odd++;
			x = 0; y++;
		end
		if (vs && !vs_d) begin
			len = t54 - t_vs; t_vs = t54;
			if (whole && judge) begin
				good++;
				if (y != (crt ? 240 : 720)) begin odd++; $display("  frame of %0d lines", y); end
				if (crt ? len != 899184 : len < 909470 || len > 909471) begin odd++; $display("  frame of %0d clocks at 54 MHz", len); end
			end
			frames++; y = 0; whole = dut.transport_running;
		end
		vs_d = vs;
	end
end
int fails = 0;
// step NAME: the picture settles, then N whole frames
task automatic step(input string name, input bit c, input bit nat, input int n);
	bit ok;
	crt = c; native_art = nat; judge = 0;
	dut.hps_io.status_r[10] = ~c;
	wait (dut.transport_active_crt == c);
	repeat (2) @(posedge vs);
	fork wait (dut.transport_running); #100ms; join_any
	disable fork;
	// one frame for the mask's restart and one for the segments' milliseconds
	repeat (2) @(posedge vs);
	@(negedge vs) whole = 0; judge = 1; wrong = 0; good = 0; odd = 0; lits = 0; faults = 0; shown = 0;
	repeat (n + 1) @(posedge vs);
	@(negedge vs) judge = 0;
	ok = wrong == 0 && good == n && odd == 0 && faults == 0 && lits > 0 && dut.gameandwatch.crt_assets_valid == nat;
	$display("%s %s: %0d whole frames, %0d wrong pixels, %0d under a segment, %0d odd counts, %0d faults, artwork flag %0d",
		ok ? "ok  " : "FAIL", name, good, wrong, lits, odd, faults, dut.gameandwatch.crt_assets_valid);
	if (!ok) fails++;
endtask
bit quick = 0;
initial begin
	void'($value$plusargs("gap=%d", GAP)); void'($value$plusargs("short=%d", SHORT)); quick = $test$plusargs("quick") != 0;
	repeat (50) @(posedge clk);
	reset = 0;
	#400us;
	load(1);
	$display("package loaded, words %0d clocks apart, %0d clocks of ioctl_wait", GAP, stalls);
	step("360x240", 1, 1, 2);
	step("720x720", 0, 1, quick ? 1 : 3);
	if (!quick) begin
		step("360x240 again", 1, 1, 2);
		step("720x720 again", 0, 1, 1);
		// the source without its pause gains 5431 pixels a second and fills the FIFO: one overflow, then a clean picture
		faults = 0;
		force dut.native_source_pause = 1'b0;
		fork wait (faults != 0); #250ms; join_any
		disable fork;
		release dut.native_source_pause;
		$display("%s overflow: %0d fault", faults != 0 ? "ok  " : "FAIL", faults); if (faults == 0) fails++;
		step("720x720 after an overflow", 0, 1, 3);
		load(0);                                                   // over the running picture
		step("old package, 360x240", 1, 0, 2);
		step("old package, 720x720", 0, 0, 2);
		load(1);
		step("the first package again", 1, 1, 2);
		reset = 1; #3us reset = 0;
		step("720x720 after RESET", 0, 1, 2);
	end
	if (fails == 0) $display("PASS"); else $display("FAIL verdict: %0d", fails);
	$finish;
end
initial begin #6s; $display("FAIL timeout"); $finish; end
endmodule

// the framework's hps_io as this core uses it; the bench writes its registers
module hps_io #(parameter CONF_STR = "", WIDE = 0) (
	input wire clk_sys, inout wire [383:0] HPS_BUS, inout wire [35:0] EXT_BUS, inout wire [21:0] gamma_bus,
	output wire [1:0] buttons, output wire forced_scandoubler, output wire [127:0] status, input wire [127:0] status_in,
	input wire status_set, input wire [15:0] status_menumask, input wire video_rotated, input wire new_vmode, input wire info_req,
	input wire [7:0] info, output wire ioctl_upload, input wire ioctl_upload_req, input wire [7:0] ioctl_upload_index,
	output wire ioctl_download, output wire ioctl_wr, output wire [26:0] ioctl_addr, output wire [15:0] ioctl_dout,
	input wire [15:0] ioctl_din, output wire [15:0] ioctl_index, input wire ioctl_wait, output wire [10:0] ps2_key,
	output wire [31:0] joystick_0, output wire [31:0] joystick_1);
logic [127:0] status_r = 0; logic download = 0, wr = 0; logic [26:0] addr = 0; logic [15:0] dout = 0;
assign status = status_r; assign ioctl_download = download; assign ioctl_wr = wr; assign ioctl_addr = addr; assign ioctl_dout = dout;
assign buttons = 0; assign forced_scandoubler = 0; assign ioctl_upload = 0; assign ioctl_index = 1; assign ps2_key = 0;
assign joystick_0 = 0; assign joystick_1 = 0;
endmodule

module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1, output wire locked);
int n = 0;
assign outclk_0 = gnw_core_tb.clk; assign outclk_1 = gnw_core_tb.clk_ph; assign locked = n == 100;
always @(posedge refclk) if (rst) n <= 0; else if (n < 100) n <= n + 1;
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
int n = 0;
assign outclk_0 = gnw_core_tb.clk54; assign locked = n == 120;
always @(posedge refclk) if (rst) n <= 0; else if (n < 120) n <= n + 1;
endmodule
