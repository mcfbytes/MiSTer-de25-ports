// SPDX-License-Identifier: GPL-3.0-or-later
// emu itself, as MacLC_DE25.qsf builds it, with real clocks, the real hps_io and OCRAM download player (GAP from the
// project), and the strict SDRAM model: a made-up ROM is loaded from the moment the PLL locks, then read back from the chip;
// then the monitor setting changes twice, each time with a reset, and the picture's rate is measured. Run by mlc_emu.sh.
`timescale 1ps/1ps

// the core IOPLL: 65, 32.5 (edges aligned) and 65 MHz at 11500 ps
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output reg locked);
reg c0 = 0, c1 = 0, c2 = 0;
initial begin #100000; forever begin c0 = 1; c1 = ~c1; #7692; c0 = 0; #7692; end end
initial begin #111500; forever begin c2 = 1; #7692; c2 = 0; #7692; end end
assign outclk_0 = c0, outclk_1 = c1, outclk_2 = c2;
initial begin locked = 0; wait(!rst); #100000000 locked = 1; end
endmodule
module mlc_vidpll #(parameter HALF = 19861)(input wire rst, output reg c, output reg locked);
initial begin c = 0; #7000; forever #HALF c = ~c; end
initial begin locked = 0; wait(!rst); #100000000 locked = 1; end
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
mlc_vidpll #(19861) p(.rst(rst), .c(outclk_0), .locked(locked));
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
mlc_vidpll #(31919) p(.rst(rst), .c(outclk_0), .locked(locked));
endmodule
module de25_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, input wire ena, output wire outclk);
reg e0 = 0, e1 = 0;
always @(negedge inclk0x) e0 <= ~clkselect & ena & ~e1;
always @(negedge inclk1x) e1 <=  clkselect & ena & ~e0;
assign outclk = (inclk0x & e0) | (inclk1x & e1);
endmodule

module tb;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg clka = 0;  always #20345 clka = ~clka;
reg rst = 1, refrst = 1; initial begin #1000000 refrst = 0; #1000000 rst = 0; end

// the link: the player's nets on hps_io's bus, as sys_top_de25 joins them
wire [383:0] bus;
wire         sclk = bus[36];
wire   [3:0] sel; wire strobe; wire [15:0] ldin;
assign bus[45:38] = 8'd0;
assign bus[35:33] = {sel[1], sel[0], strobe};
assign bus[31:16] = ldin;
reg         w_v = 0, w_head = 0; reg [31:0] w_d = 0;
wire        a_go, rest;
hps_ocram_fplay #(.GAP(`MISTER_OCRAM_FIO_GAP)) player(.clk_sys(sclk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go),
	.a_d(), .rest(rest), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(), .hold(), .sel(sel), .strobe(strobe), .din(ldin));

wire [15:0] dq; wire [12:0] A; wire [1:0] BA; wire sdclk, dqml, dqmh, ncs, ncas, nras, nwe, vclk, hs, vs, de;
emu dut (.CLK_50M(clk50), .PLL_REFCLK(clk50), .PLL_REFRST(refrst), .RESET(rst), .HPS_BUS(bus), .CLK_AUDIO(clka),
	.CLK_VIDEO(vclk), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080),
	.SDRAM_CLK(sdclk), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(dq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs),
	.SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nWE(nwe), .DDRAM_BUSY(1'b1), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
	.UART_CTS(1'b1), .UART_RXD(1'b1), .UART_DSR(1'b1), .USER_IN(7'h7F), .OSD_STATUS(1'b0), .SD_MISO(1'b1), .SD_CD(1'b1));
st_sdram_model #(.TCK(15384), .WLOG(4)) chip(.clk(sdclk), .a(A), .ba(BA), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe),
	.dqml(dqml), .dqmh(dqmh), .dq(dq));

task entry(input head, input [31:0] d); begin
	@(posedge sclk); #2000 w_d = d; w_head = head; w_v = 1;
	@(posedge sclk); #2000 w_v = 0;
	while(!a_go) @(negedge sclk);
end endtask
// one frame of n link words from f[] on a select: 0 the commands, 1 the files
reg [15:0] f [0:1023];
task frame(input integer s, input integer n, input integer gaps); integer i; begin
	entry(1, (((n + 1) / 2)) | (s << 16) | ((n & 1) << 23));
	for(i = 0; i < n; i = i + 2) begin
		if(gaps != 0) repeat($urandom & gaps) @(posedge sclk);
		entry(0, {(i + 1 < n) ? f[i + 1] : 16'd0, f[i]});
	end
	while(!rest) @(negedge sclk);
end endtask
task status(input [15:0] v); begin
	f[0] = 16'h1E; f[1] = v; for(int i = 2; i < 9; i = i + 1) f[i] = 0;
	frame(0, 9, 0);
end endtask

localparam N = 8192;                                      // words of the ROM
reg [15:0] rom [0:N-1];
integer i, j, k, errors = 0, bad = 0;
time t0, t1;
// a word of the ROM: from word address $500000, big-endian, by rtl/sdram.v's split
function integer at(input integer w); reg [22:0] a; begin
	a = 23'h500000 + w; at = chip.idx(a[21:20], {1'b0, a[19:8]}, {1'b0, a[22], a[7:0]});
end endfunction

// the picture's clock, edge by edge, and the lines and fields. A change of rate may be seen only while the picture is off
integer pclk = 0, nhs = 0, nvs = 0, glitch = 0, live_change = 0, quiet_sync = 0;
time    last = 0, per = 0, t_q = 0, t_quiet = 0;
reg     hs_l = 0, vs_l = 0;
always @(posedge vclk) begin
	pclk = pclk + 1;
	if(last != 0) begin
		if($time - last < 39000) glitch = glitch + 1;
		if(per != 0 && ($time - last > per + 200 || $time - last + 200 < per) && !dut.vidrst_s) live_change = live_change + 1;
		per = $time - last;
	end
	last = $time;
	if(hs && !hs_l) begin nhs = nhs + 1; if(dut.vidrst_s && $time > t_q + 1000000) quiet_sync = quiet_sync + 1; end
	if(vs && !vs_l) nvs = nvs + 1;
	hs_l = hs; vs_l = vs;
end
always @(posedge dut.pix_quiet) t_q = $time;
always @(negedge dut.pix_quiet) t_quiet = $time - t_q;

// two fields: the clock's rate, the clocks in a line, the lines in a field
task measure(input string name, input integer want_hz, input integer want_h, input integer want_v); integer p, h, v; real hz; begin
	wait(dut.n_reset && !dut.pix_quiet && !dut.vidrst_s);
	@(posedge vs); p = pclk; h = nhs; t0 = $time;
	repeat(2) @(posedge vs); p = pclk - p; h = nhs - h; t1 = $time;
	hz = p * 1.0e12 / (t1 - t0);
	$display("%s: %0.0f Hz, %0d clocks in a line, %0d lines in a field; quiet for %0d us before it", name, hz, p / h, h / 2, t_quiet / 1000000);
	if(hz > want_hz * 1.0005 || hz < want_hz * 0.9995 || p != 2 * want_h * want_v || h != 2 * want_v) begin errors = errors + 1; $display("BAD picture %s", name); end
end endtask

initial begin
	$urandom(1);
	for(i = 0; i < N; i = i + 1) rom[i] = $urandom;
	wait(dut.pll_locked); repeat(4) @(posedge sclk);
	status(16'h0000);
	f[0] = 16'h55; f[1] = 0; frame(1, 2, 0);
	f[0] = 16'h53; f[1] = 16'hFF; frame(1, 2, 0);
	t0 = $time;
	for(i = 0; i < N; i = i + 256) begin
		f[0] = 16'h54; for(j = 0; j < 256; j = j + 1) f[j + 1] = rom[i + j];
		frame(1, 257, (i & 256) ? 0 : 31);
	end
	f[0] = 16'h53; f[1] = 0; frame(1, 2, 0);
	repeat(200) @(posedge sclk);
	for(i = 0; i < N; i = i + 1) if(chip.mem[at(i)] !== {rom[i][7:0], rom[i][15:8]}) begin
		bad = bad + 1;
		if(bad < 4) $display("BAD ROM word %0d: %h, not %h", i, chip.mem[at(i)], {rom[i][7:0], rom[i][15:8]});
	end
	$display("ROM: %0d words in %0d us, %0d wrong; %0d writes at the chip", N, ($time - t0) / 1000000, bad, chip.n_wr);
	if(chip.n_wr != N) begin errors = errors + 1; $display("BAD number of writes"); end
	measure("640x480", 25175000, 800, 525);
	for(k = 0; k < 2; k = k + 1) begin
		status(k == 0 ? 16'h0401 : 16'h0001);             // "Apply and reset" with the other monitor
		repeat(100) @(posedge sclk);
		status(k == 0 ? 16'h0400 : 16'h0000);
		#1000000000;
		if(!dut.pix_quiet) begin errors = errors + 1; $display("BAD: no quiet time after the change"); end
		if(k == 0) measure("512x384", 15664440, 640, 407); else measure("640x480", 25175000, 800, 525);
		if(t_quiet < 64'd80000000000 || t_quiet > 64'd90000000000) begin errors = errors + 1; $display("BAD quiet time"); end
	end
	$display("picture: %0d short clocks, %0d changes of rate while it was on, %0d syncs while it was off", glitch, live_change, quiet_sync);
	chip.report("chip");
	i = chip.v_setup + chip.v_hold + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_tras + chip.v_noact +
	    chip.v_actopen + chip.v_refopen + chip.v_dqclash + chip.v_trcd;
	if(i != 0 || chip.n_ref < 1000 || chip.n_mode != 3) begin errors = errors + 1; $display("BAD chip: %0d violations, %0d refreshes, %0d start-ups", i, chip.n_ref, chip.n_mode); end
	if(errors == 0 && bad == 0 && glitch == 0 && live_change == 0 && quiet_sync == 0 && nvs > 6) $display("PASS"); else $display("FAIL");
	$finish;
end
initial begin #(64'd800000000000); $display("FAIL: it did not end"); $finish; end
endmodule
