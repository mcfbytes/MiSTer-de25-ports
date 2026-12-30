// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/smashtv_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the SDRAM chip and
// smashtv_prog.py's made-up ROMs. Built with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module pll(input wire refclk_clk, reset_reset, output wire outclk0_clk, outclk1_clk, outclk2_clk, locked_export);
de25_pll_core p(.refclk(refclk_clk), .rst(reset_reset), .outclk_0(outclk0_clk), .outclk_1(outclk1_clk), .outclk_2(outclk2_clk), .locked(locked_export));
endmodule
// what dpram_tdp.sv sets on Cyclone V: q one clock after the address, a port's own write as new data, the other's as old data
module altsyncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 1, width_b = 1, widthad_b = 1, numwords_b = 1,
	outdata_reg_a = "", outdata_reg_b = "", address_reg_b = "", indata_reg_b = "", wrcontrol_wraddress_reg_b = "", byteena_reg_b = "", rdcontrol_reg_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", read_during_write_mode_mixed_ports = "", ram_block_type = "",
	intended_device_family = "", power_up_uninitialized = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "",
	clock_enable_output_b = "", lpm_type = "")
	(input clock0, input [widthad_a-1:0] address_a, address_b, input [width_a-1:0] data_a, data_b, input wren_a, wren_b, output reg [width_a-1:0] q_a, q_b,
	input aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b, clocken0, rden_a, rden_b, output [2:0] eccstatus);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	q_a <= wren_a ? data_a : mem[address_a]; q_b <= wren_b ? data_b : mem[address_b];
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
end
endmodule
`endif
// the 96.6 MHz clock, the core's at a quarter of it, the SDRAM's at the phase of de25/core_mhz. The DE10 text has no flops on
// the lock, so that its lock comes two of the core's clocks later here
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, outclk_2, output reg locked);
localparam integer H = 5174;
integer n = 0;
initial begin outclk_0 = 0; outclk_1 = 0; locked = 0;
	forever begin #H outclk_0 = 1; n = n + 1; if (n % 4 == 0) outclk_1 = 1; if (n % 4 == 2) outclk_1 = 0; if (n == `LOCK) locked <= 1; #H outclk_0 = 0; end end
initial begin outclk_2 = 0; #(H + `PHASE); forever begin outclk_2 = 1; #H outclk_2 = 0; #H; end end
endmodule

module smashtv_emu_tb;
int unsigned FRAMES = 4, BAD = 0, QUICK = 0, TRACE = 0, STEP = 100000, FROM = 0, TO = 0; string ROM; reg [127:0] OPT = 0;
reg go = 0;                                // from the end of the load on; upstream's loader lets the CPU run before it, over an empty SDRAM
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1; initial begin #2000000 rst = 0; end
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep; wire [7:0] r, g, b; wire [15:0] al, ar;
`ifdef MISTER_LW
wire [383:0] bus;
assign bus[94:46] = 0;
`else
wire [45:0] bus;                           // the DE10 text has the bus without the LW lines
`endif
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.SD_MISO(1'b0), .SD_CD(1'b0), .DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.sdram.dq_oe;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
localparam STRICT = 1;
`else
localparam STRICT = 0;                     // the DE10's board has another chip, and its text breaks this one's tRAS
`endif
smashtv_sdram_model #(.STRICT(STRICT), .PLAIN(1)) chip
	(.clk_pin(CK), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(ctl_oe), .dq_o(dqo), .dq_o_oe(dqoe));

// ---- the link: the download player's frames, and the status and pad words straight on the bus
wire clk = emu.clk_sys;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : 1'b0;
assign bus[45:38] = 0;
int unsigned wrong = 0, waits = 0;
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 9000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
// +quick: the player sends the first 512 bytes of each file, the rest is put into the chip as the loader would have done
reg [7:0] file [0:'h9FFFF]; int size [0:2];
function automatic int word(input int ix, input int i); return ix == 0 ? (i - `HEAD) >> 1 : ix == 1 ? 'h500000 + (i >> 1) : 'h540000 + (i >> 1); endfunction
function automatic [7:0] want(input int ix, input int i); int q, k;          // the graphics: four pixels of six planes from four bytes
	if (ix != 0 || i < `PROGB + `HEAD) return file[i];
	q = ((i - `HEAD) & ~3) + `HEAD; k = (i - `HEAD) & 3;
	return {2'b00, file[q+2][2*k +: 2], file[q+1][2*k +: 2], file[q][2*k +: 2]};
endfunction
task automatic load(input int ix); int n, f, all;
	f = $fopen($sformatf("%s%0d", ROM, ix), "rb"); all = $fread(file, f); $fclose(f); size[ix] = (QUICK && all > 512) ? 512 + (ix == 0 ? `HEAD : 0) : all;
	fw[0] = 16'h55; fw[1] = {8'd0, 8'(ix)}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size[ix]; p += n) begin
		n = (size[ix] - p > 256) ? 256 : size[ix] - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, file[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
	for (int i = (ix == 0) ? `HEAD : 0; i < all; i++) begin
		if (i >= size[ix]) begin if (i & 1) chip.mem[word(ix, i)][15:8] = want(ix, i); else chip.mem[word(ix, i)][7:0] = want(ix, i); end
		if (((i & 1) == 0 ? chip.mem[word(ix, i)][7:0] : chip.mem[word(ix, i)][15:8]) !== want(ix, i)) fail("a byte of an image in the SDRAM");
	end
endtask
task automatic words(input [15:0] cmd, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i <= n; i++) begin io_d <= (i == 0) ? cmd : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- every bus, signed on every clk_sys from the first on
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, ssig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, loud = 0, colours = 0, nmem = 0, nblit = 0, sram [0:7], illegal = 0; reg vs_q = 0, de_q = 0;
reg [23:0] rgb_q = 0; reg [15:0] al_q = 0;
`define C emu.core
`define S emu.sndbrd
wire [191:0] now = {`C.mem_req, `C.mem_we, `C.mem_addr, `C.mem_ack, `C.mem_ack ? `C.mem_rdata : 32'd0, `C.mem_we ? `C.mem_wdata : 32'd0, `C.pc_o,
	emu.gfx_req, emu.gfx_ack, emu.main_req, emu.main_ack, emu.prog_req, emu.prog_ack, `C.u_vram.a_we, `C.u_vram.a_addr, `C.u_vram.pb_we, emu.reset, emu.ce_pix,
	`C.blit_busy, `C.dint_pulse, emu.ioctl_wait};
wire [63:0] snow = {`S.cpu_addr, `S.cpu_dout, `S.cpu_rnw, `S.e_fall, `S.cpu_din & {8{`S.E}}, `S.rom_stall, `S.snd_rom_req, `S.ym_dout, `S.ym_irq_n};
function automatic longint unsigned h(input longint unsigned s, input [63:0] v); return (s ^ v) * 64'h100000001b3 + (s >> 47); endfunction
always @(posedge clk) begin
	runclk <= runclk + 1;
	sig  <= h(sig, now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2});
	ssig <= h(ssig, snow);
	asig <= h(asig, {32'd0, al, ar});
	vsig <= h(vsig, {36'd0, r, g, b, hs, vs, de, cep});     // the core's outputs, after all its video modules
	al_q <= al; if (al != al_q) loud <= loud + 1;
	if (`C.mem_req && `C.mem_ack && go) nmem <= nmem + 1;
	if (`C.u_blit.irq_set) nblit <= nblit + 1;
	if (`S.wr && `S.addr_r[15:3] == 13'h2) sram[`S.addr_r[2:0]] <= sram[`S.addr_r[2:0]] + 1;
	if (`C.u_cpu.illegal_opcode_o && go && !emu.reset) begin illegal <= illegal + 1; if (illegal == 0) $display("FAIL an opcode the CPU does not know, PC %h", `C.pc_o); end
	if (runclk % STEP == 0) $display("SIG %0d %h %h %h %h", runclk, sig, ssig, asig, vsig);
	if (bus[37]) waits <= waits + 1;
	if (runclk >= FROM && runclk < TO) $display("BUS %0d %h %h", runclk, now, snow);           // +from, +to: to find a difference
	if (`C.mem_req && `C.mem_ack && go && nmem < TRACE) $display("MEM %0d %s %h %h size %0d PC %h", runclk, `C.mem_we ? "wr" : "rd", `C.mem_addr, `C.mem_we ? `C.mem_wdata : `C.mem_rdata, `C.mem_size, `C.pc_o);
end
always @(posedge vclk) if (cep && go && !emu.reset) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes", fr, lines, pix, nonblack, colours);
		if (fr > 1 && OPT == 0 && (lines != 256 || pix != 256 * (`TOT ? 400 : 410))) fail("the picture's size");
		if (fr > 2 && (nonblack < 20000 || colours < 1500)) fail("the picture is empty");
		pix <= 0; lines <= 0; nonblack <= 0; colours <= 0;
	end
end
int nsnd0;
initial begin #1; foreach (sram[i]) sram[i] = 0;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD)); void'($value$plusargs("quick=%d", QUICK)); void'($value$plusargs("trace=%d", TRACE)); void'($value$plusargs("step=%d", STEP));
	void'($value$plusargs("from=%d", FROM)); void'($value$plusargs("to=%d", TO)); void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("st=%h", OPT));
	while (!emu.sdram.ready) @(posedge clk);
	repeat (2000) @(posedge clk);
	words(16'h1e, OPT | 128'd1, 8);                                                          // Main holds the core in reset while it loads
	words(16'h02, 128'h0000_0135, 2); words(16'h03, 128'h0000_028a, 2);                     // two pads
	load(0); load(1); if (`TOT) load(2);
	if (BAD != 0) chip.mem[BAD] = ~chip.mem[BAD];
	go = 1;
	words(16'h1e, OPT, 8);
	if (emu.reset) fail("the start");
	fr = 0; lines = 0; pix = 0;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if (chip.mem['h420000 + 'h8000] < 2) fail("the CPU's loop does not run");
		if (chip.mem['h420000 + 'h8002] < FRAMES - 1) fail("no display interrupts");
		if (chip.mem['h420000 + 'h8006] < 2) fail("no blitter interrupts");
		if (nblit < 3 || nmem < 1000) fail("the blitter or the bus stands still");
		if (sram[0] < 20 || sram[5] < 20 || sram[6] < 2) fail("the 6809's loop, its timer interrupt or its commands");
		if (loud < 1000) fail("no sound");
	end
	$display("END %0d clocks run, %0d waits; %0d rounds, %0d display and %0d blitter interrupts, %0d blits, %0d bus cycles; 6809: %0d rounds, %0d timer interrupts, %0d commands; %0d sound steps; SDRAM %0d reads, %0d refreshes, longest gap %0d ns",
		runclk, waits, chip.mem['h428000], chip.mem['h428002], chip.mem['h428006], nblit, nmem, sram[0], sram[5], sram[6], loud, chip.reads, chip.refreshes, chip.worst_ref / 1000);
	if (wrong + chip.errors + illegal == 0) $display("PASS smashtv_emu"); else $display("FAIL smashtv_emu: %0d wrong, %0d chip errors", wrong, chip.errors);
	$finish;
end
endmodule
