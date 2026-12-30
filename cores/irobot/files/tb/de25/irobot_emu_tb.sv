// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, started as Main starts the released MRA: the ROM set (index 0) and the saved NVRAM (1) and the DIP
// switches (254) over the OCRAM download player; the options; the reset off; pads, sticks, the service switch; the NVRAM read back; a reset.
// Built twice, with MISTER_DE25 and as the DE10 text: a signature of every clock of both clocks from the start of the board on.
`timescale 1ns/1ps
module irobot_clocks(output reg c20 = 0, output reg c12 = 0);      // 50.000 and 82.672 ns, never two edges at once
always #25 c20 = ~c20;
initial begin #7.007; forever #41.336 c12 = ~c12; end
endmodule
`ifdef MISTER_DE25
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output reg locked = 0);
assign outclk_0 = irobot_emu_tb.c20; assign outclk_1 = 0; always @(posedge refclk) locked <= !rst;
endmodule
module de25_pll_vid(input refclk, input rst, input permit_cal, output outclk_0, output locked);
assign outclk_0 = irobot_emu_tb.c12, locked = permit_cal && !rst;
endmodule
`else
module pll(input refclk, input rst, output outclk_0, output locked); assign outclk_0 = irobot_emu_tb.c20, locked = !rst; endmodule
module irobot_cpu_pll(input refclk, input rst, output outclk_0, output locked); assign outclk_0 = irobot_emu_tb.c12, locked = !rst; endmodule
`endif
module irobot_emu_tb;
wire c20, c12; irobot_clocks clocks(.c20(c20), .c12(c12));
reg c50 = 0; always #10 c50 = ~c50;
reg rst = 1; initial begin #6000 rst = 0; end
int FRAMES = 6; bit [127:0] ST = 0; string ROM = "rom.bin";
wire [383:0] bus;
wire vclk, hs, vs, de, cep; wire [7:0] r, g, b; wire [1:0] sl; wire [15:0] al, ar; wire [12:0] ax, ay;
emu emu(.CLK_50M(c50),
`ifdef MISTER_DE25
	.PLL_REFCLK(c50), .PLL_REFRST(1'b0),
`endif
	.RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VGA_SL(sl), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(1'b0),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.SD_MISO(1'b0), .SD_CD(1'b0), .DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0));

// ---- the link: the download player's frames, and option, pad and upload words straight on the bus
wire clk = c20;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, fp_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0;
task automatic ck(input string what, input bit ok); $display("%s %s", ok ? "ok  " : "FAIL", what); if (!ok) wrong++; endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 60000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:(1<<18)-1];
int unsigned waited = 0, taken = 0; always @(posedge clk) begin if (bus[37]) waited <= waited + 1; if (emu.core_i.ld_wr) taken <= taken + 1; end
task automatic load(input [15:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h00FF; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, img[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	word(op); for (int i = 0; i < n; i++) word(v[i*16 +: 16]);
	io_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic fio(input [15:0] op, input [15:0] v); fp_en <= 1; repeat (3) @(posedge clk); word(op); word(v); fp_en <= 0; repeat (6) @(posedge clk); endtask

// ---- the running machine, signed on every clock from its start on
`define C emu.core_i
`define B emu.core_i.board
localparam [63:0] P = 64'h100000001b3, S0 = 64'hcbf29ce484222325;
longint unsigned csig = S0, msig = S0, asig = S0, vsig = S0, psig = S0, dsig = S0;
int unsigned novs = 0, n12 = 0, n20 = 0, dots = 0, lit = 0, nd = 0, fr = 0, whole = 0, loud = 0, plots = 0, maths = 0, vgs = 0, irqs = 0, firqs = 0, clash = 0, badlist = 0, wdogs = 0, reads = 0;
reg go = 0, mb_q = 0, vb_q = 0, irq_q = 1, firq_q = 1, vq = 0, cut = 0, quiet = 0; wire on = !emu.core_reset && emu.loaded;
wire [63:0] cpu = {`C.cpu_bus_addr, `C.cpu_bus_din, `C.cpu_bus_dout, `C.cpu_bus_rw, `C.cpu_accepted, `B.irq_n, `B.firq_n, `C.math_busy, `C.video_busy, `C.wdog_reset, `B.vblank_status, `B.statwr, `B.out0, `B.bankctl};
wire [63:0] mat = {`B.math_y, `B.math_pc, `B.math_comm_we, `B.math_comm_addr, `B.icy_fb_we, `B.icy_fb_addr, `B.icy_fb_data, 2'b0} ^ {`B.math_comm_dout, `B.icy_mem_data, 32'd0};
wire [63:0] snd = {al, `C.pokey_dout, `C.pokey_ch0, `C.pokey_ch1, `C.pokey_ch2, `C.pokey_ch3, `B.nvram_data[3:0], 4'd0} ^ {56'd0, `B.adc_data};
wire [63:0] pix = {r, g, b, hs, vs, de, cep, sl, 34'd0} ^ {24'd0, `C.red, `C.green, `C.blue, `C.hsync, `C.vsync, `C.ce_pixel, `C.hblank, `C.vblank, ax[1:0], ay[1:0], emu.nvram_dirty, 6'd0};
// a port of a two-port RAM reads what the other writes in that clock: no value is promised there, on either board
wire hit_math = `B.mathbox.memory.math_we && `B.mathbox.memory.math_address == `B.math_cpu_addr[12:1] || `B.math_cpu_we && `B.mathbox.memory.math_address == `B.math_cpu_addr[12:1];
wire hit_comm = `B.comm_cpu_we && (`B.statwr[7] ? `B.commram.bank1_device_addr : `B.commram.bank0_device_addr) == `B.comm_cpu_addr[11:1];
always @(posedge c12) begin
	if (on && !go) begin go <= 1; $display("SIG start %t", $realtime); end
	if (go) begin
		n12 <= n12 + 1;
		csig <= (csig ^ cpu ^ `C.cpu_state[63:0] ^ {16'd0, `C.cpu_state[111:64]}) * P + (csig >> 47);
		msig <= (msig ^ mat) * P + (msig >> 47); asig <= (asig ^ snd) * P + (asig >> 47);
		if (al != 0) loud <= loud + 1; if (`B.icy_fb_we) plots <= plots + 1; if (hit_math || hit_comm) clash <= clash + 1;
		mb_q <= `C.math_busy; if (`C.math_busy && !mb_q) maths <= maths + 1; vb_q <= `B.icy_busy; if (`B.icy_busy && !vb_q) vgs <= vgs + 1;
		irq_q <= `B.irq_n; if (!`B.irq_n && irq_q) irqs <= irqs + 1; firq_q <= `B.firq_n; if (!`B.firq_n && firq_q) firqs <= firqs + 1;
		if (`C.wdog_reset) wdogs <= wdogs + 1; if (`C.icy_malformed) badlist <= badlist + 1; if (`C.cpu_accepted && `C.cpu_bus_rw) reads <= reads + 1;
		if (n12 % 20000 == 19999) $display("SIG12 %0d %h %h %h", n12, csig, msig, asig);
	end
end
always @(posedge c20) if (go) begin
	n20 <= n20 + 1; vsig <= (vsig ^ pix) * P + (vsig >> 47);
	if (n20 % 20000 == 19999) $display("SIG20 %0d %h", n20, vsig);
	vq <= vs; if (!on) cut <= 1;
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; psig <= (psig ^ {r, g, b}) * P + (psig >> 47); end
	novs <= novs + 1; if (novs == 1500000) begin $display("FAIL no VSync for 75 ms"); $finish; end
	if (vs && !vq) begin
		novs <= 0;
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %h", fr, dots, lit, psig);
		if (fr > 2 && !cut && on && lit > 5000) whole <= whole + 1;
		dots <= 0; lit <= 0; cut <= 0; psig <= S0;
	end
end

initial begin int fd, size, k, bad, wd; bit ok; bit [7:0] nv [0:255]; bit [15:0] ports;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("rom=%s", ROM));
	repeat (400) @(posedge clk);
	uio(16'h1E, 128'd1, 8);
	fd = $fopen(ROM, "rb"); size = $fread(img, fd); $fclose(fd);
	ck("the ROM set has the released MRA's length, 25c20 hex", size == 'h25C20); load(16'd0, size);
	ck($sformatf("a byte each %0d clocks: %0d taken by the board of %0d", `GAP, taken, size), taken >= size);      // counted on the other clock, so at least that
	bad = 0;
	for (int i = 0; i < 'h16000; i++) if (`B.cpu_board.board.program_rom.mem[i] !== img[i]) bad++;
	for (int i = 0; i < 1024; i++) if (`B.mathbox.control.micro_plane0[i] !== img['h22820+i][3:0] || `B.mathbox.control.micro_plane12[i] !== img['h25820+i][3:0]) bad++;
	ck($sformatf("every program byte and two microcode planes in place, %0d wrong", bad), bad == 0);
	for (int i = 0; i < 256; i++) begin nv[i] = 8'((i * 7 + 3) & 15); img[i] = nv[i]; end
	k = int'(waited); load(16'd1, 256); repeat (200) @(posedge clk); bad = 0;
	for (int i = 0; i < 256; i++) if (`B.peripherals.nvram.live[i] !== nv[i][3:0]) bad++;
	ck($sformatf("the saved NVRAM arrives, %0d wrong; the board held the link for %0d clocks", bad, waited - k), bad == 0 && int'(waited) > k);
	img[0] = 8'hC5; img[1] = 8'h5A; load(16'd254, 2);
	uio(16'h1E, ST | 128'd1, 8); repeat (1000) @(posedge clk);
	ck("loaded, and the board waits", emu.loaded && !on); ck("the DIP switches", emu.dip_switches == 16'h5AC5);
	uio(16'h1E, ST, 8);
	k = 0; while (!on && k < 20000) begin @(posedge clk); k++; end
	ck("the board starts", on);
	while (fr < 3) @(posedge clk);      // the watchdog holds the board after a reset until its counter wraps, on the arcade board too
	wd = int'(wdogs);
	bad = 0;
	for (int i = 0; i < 12; i++) begin      // the MRA's buttons from bit 4 on: Fire, View, Start 1, Start 2, Coin 1 to 3, Service
		ports = 16'h0; case (i) 4: ports[4] = 1; 5: begin ports[5] = 1; ports[7] = 1; end 6: ports[7] = 1; 7: ports[6] = 1; 8: ports[14] = 1; 9: ports[15] = 1; 10: ports[13] = 1; 11: ports[12] = 1; default: ; endcase
		if (!$test$plusargs("nopad")) uio(16'h02, 128'd1 << i, 2); else repeat (30) @(posedge clk);
		repeat (300) @(posedge clk);
		if (~{`B.in0_cpu, `B.in1_cpu} !== ports) begin bad++; $display("     button %0d: ports %h, not %h", i, ~{`B.in0_cpu, `B.in1_cpu}, ports); end
		uio(16'h02, 128'd0, 2); if (i == 11) begin uio(16'h02, 128'd1 << 11, 2); uio(16'h02, 128'd0, 2); end
	end
	ck($sformatf("each button on its own port bit, %0d of 12 wrong", bad), bad == 0);
	uio(16'h1A, {96'd0, 16'h40C0, 16'h0000}, 2);      // the stick half way, then the pad's left and up
	k = fr; while (fr < k + 2) @(posedge clk); ok = `B.control_x > 128 && `B.control_y > 128; ports = {`B.control_x, `B.control_y};
	uio(16'h02, 128'h9, 2); k = fr; while (fr < k + 2) @(posedge clk);
	ck($sformatf("the stick %h and the pad %h reach the converter", ports, {`B.control_x, `B.control_y}), ok && `B.control_x < ports[15:8] && `B.control_y < ports[7:0]); uio(16'h02, 128'd0, 2);
	k = fr; while (fr < k + FRAMES) @(posedge clk);
	wd = int'(wdogs) - wd;
	// Main fetches the save: each byte is the live array's
	fio(16'h55, 16'd1); fio(16'h53, 16'h00AA); bad = 0; fp_en <= 1; repeat (3) @(posedge clk); word(16'h54);
	for (int i = 0; i < 256; i++) begin
		repeat (8) @(posedge clk); io_d <= 0; @(posedge clk) io_st <= 1; nv[i] = {4'd0, `B.peripherals.nvram.live[i]}; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk);
		if (bus[7:0] !== nv[i]) bad++;
	end
	fp_en <= 0; repeat (6) @(posedge clk); fio(16'h53, 16'h0000);
	ck($sformatf("the save read back, %0d wrong", bad), bad == 0);
	uio(16'h1E, ST | 128'd1, 8); repeat (20000) @(posedge clk); ck("the menu's reset stops the board", !on);
	k = int'(reads); uio(16'h1E, ST, 8); repeat (500000) @(posedge clk); ck("and it starts again", on && int'(reads) > k + 10000);
	ck($sformatf("%0d mathbox runs, %0d pictures drawn, %0d dots plotted, %0d reads of a byte in the clock that writes it", maths, vgs, plots, clash), maths > 5 && vgs > 5 && plots > 20000 && clash > 0);
	ck($sformatf("%0d IRQ, %0d FIRQ, %0d clocks with a list marked bad, %0d of watchdog", irqs, firqs, badlist, wd), irqs > 10 && firqs > 5 && badlist > 0 && wd == 0);
	ck($sformatf("sound for %0d of %0d clocks, %0d whole pictures", loud, n12, whole), loud > n12 / 4 && whole > 1);
`ifdef MISTER_DE25
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s irobot_emu, %0d and %0d clocks run", wrong == 0 ? "PASS" : "FAIL", n12, n20); $finish; forever @(posedge clk);
end
endmodule
