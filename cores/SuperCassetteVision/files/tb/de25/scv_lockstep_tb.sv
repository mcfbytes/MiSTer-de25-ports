// SPDX-License-Identifier: GPL-3.0-or-later
// The whole console (module scv) running a made-up program. tb/de25/scv_lockstep.sh builds it twice, from upstream's
// text and from the DE25 text, and compares the two traces: picture, sound and the CPU's bus on every clock.
// Trace: a running hash of these and of the address inside the CPU, and of the sound chip's program counter and bus each 4096 clocks; between +from= and +to=, every clock's values.
`timescale 1ns/1ps

module scv_lockstep_tb;

import scv_pkg::*;

logic clk = 0;
always #17 clk = ~clk;

logic        resb = 0, sel_boot = 0, sel_chr = 0, sel_apu = 0, sel_cart = 0, valid = 0;
logic [16:0] addr = 0;
logic  [7:0] data = 0;
hmi_t        hmi = '0;
int          map = 0, pal = 0, osc = 0;
wire         pce, de, hs, vs;
wire  [23:0] rgb;
wire   [8:0] aud;

mapper_t mapper;
palette_t palette;
overscan_mask_t overscan;
assign mapper   = mapper_t'(map[3:0]);
assign palette  = palette_t'(pal[0]);
assign overscan = overscan_mask_t'(osc[1:0]);

scv dut(.CLK(clk), .RESB(resb),
	.ROMINIT_SEL_BOOT(sel_boot), .ROMINIT_SEL_CHR(sel_chr), .ROMINIT_SEL_CART(sel_cart), .ROMINIT_SEL_APU(sel_apu),
	.ROMINIT_ADDR({8'd0, addr}), .ROMINIT_DATA(data), .ROMINIT_VALID(valid),
	.MAPPER(mapper), .VDC_PALETTE(palette), .VDC_OVERSCAN_MASK(overscan), .HMI(hmi),
	.VID_PCE(pce), .VID_DE(de), .VID_HS(hs), .VID_VS(vs), .VID_RGB(rgb), .AUD_PCM(aud));

string boot, cart, trace;
int    fd, clocks = 4000000, from = 0, to = 0, cartlen, n = 0;
bit    run = 0;
logic [7:0] rom_img [0:6143];
logic [7:0] cart_img [0:131071];

// one byte every four clocks, the OCRAM player's fastest rate
task put(input int which, input int a, input logic [7:0] d);
	@(posedge clk);
	sel_boot <= which == 0; sel_chr <= which == 1; sel_apu <= which == 2; sel_cart <= which == 3;
	addr <= a[16:0]; data <= d;
	@(posedge clk); valid <= 1;
	@(posedge clk); valid <= 0;
	@(posedge clk);
endtask

initial begin
	if (!$value$plusargs("boot=%s", boot) || !$value$plusargs("cart=%s", cart) || !$value$plusargs("trace=%s", trace) ||
	    !$value$plusargs("cartlen=%d", cartlen)) $fatal(1, "scv_lockstep_tb: +boot= +cart= +cartlen= +trace= needed");
	void'($value$plusargs("clocks=%d", clocks));
	void'($value$plusargs("from=%d", from));
	void'($value$plusargs("to=%d", to));
	void'($value$plusargs("map=%d", map));
	void'($value$plusargs("pal=%d", pal));
	void'($value$plusargs("osc=%d", osc));
	$readmemh(boot, rom_img);
	$readmemh(cart, cart_img, 0, cartlen - 1);
	fd = $fopen(trace, "w");
	repeat (100) @(posedge clk);
	for (int i = 0; i < 4096; i++) put(0, i, rom_img[i]);
	for (int i = 0; i < 1024; i++) put(1, i, rom_img[4096 + i]);
	for (int i = 0; i < 1024; i++) put(2, i, rom_img[5120 + i]);
	for (int i = 0; i < cartlen; i++) put(3, i, cart_img[i]);
	sel_boot <= 0; sel_chr <= 0; sel_apu <= 0; sel_cart <= 0;
	repeat (100) @(posedge clk);
	resb <= 1; run <= 1;
end

// pads and keys move now and then, the same way in both builds
always @(posedge clk) if (run && n[15:0] == 16'hFFFF) hmi <= {hmi[23:0], ~(hmi[24] ^ hmi[2])};

wire [62:0] now = {pce, de, hs, vs, rgb, aud, dut.cpu_a, dut.cpu_rdb, dut.cpu_wrb, dut.cpu_db_o};
logic [63:0] h = 64'hcbf29ce484222325;
logic  [8:0] aud_q = 0;
logic        wr_q = 1;
int c_wram = 0, c_cram = 0, c_vram = 0, c_bgm = 0, c_oam = 0, c_reg = 0, c_apu = 0, c_px = 0, c_aud = 0;
bit [2047:0] ir_seen = '0;
bit [511:0] pc_seen = '0;
wire [15:0] ca = dut.cpu.core_a;

always @(posedge clk) if (run) begin
	n <= n + 1;
	h <= ((h ^ {1'b0, now}) * 64'h00000100000001b3) ^
		{20'd0, dut.apu.pc, dut.apu.db, ca};     // the sound chip's inside; ca: accesses inside the CPU chip do not reach cpu_a
	if (n[11:0] == 0) $fdisplay(fd, "%0d %h", n, h);
	if (n >= from && n < to) $fdisplay(fd, "  %0d px %b%b%b%b %h aud %h a %h rd %b wr %b do %h", n, pce, de, hs, vs, rgb, aud,
		dut.cpu_a, dut.cpu_rdb, dut.cpu_wrb, dut.cpu_db_o);
	// coverage: one count for each CPU write, by what it reaches
	wr_q <= dut.cpu.core_wrb;
	if (wr_q && !dut.cpu.core_wrb) begin
		if (ca >= 16'hFF80) c_wram <= c_wram + 1;
		else if (ca >= 16'hE000) c_cram <= c_cram + 1;
		else if (ca >= 16'h1000 && !ca[15]) begin
			if (!ca[12]) c_vram <= c_vram + 1;
			else case (ca[11:9])
				3'd0: c_bgm <= c_bgm + 1;
				3'd1: c_oam <= c_oam + 1;
				3'd2: c_reg <= c_reg + 1;
				3'd3: c_apu <= c_apu + 1;
				default: ;
			endcase
		end
	end
	if (pce && dut.vdc.sofp_px != 0) c_px <= c_px + 1;    // a sprite pixel read back from the line buffers
	aud_q <= aud;
	ir_seen[dut.cpu.core.ir] <= 1;
	pc_seen[dut.apu.pc[8:0]] <= 1;
	if (aud != aud_q) c_aud <= c_aud + 1;
	if (n == clocks) begin
		$fclose(fd);
		$display("COVER wram %0d cram %0d vram %0d bgm %0d oam %0d reg %0d apu %0d sprite %0d", c_wram, c_cram, c_vram, c_bgm,
			c_oam, c_reg, c_apu, c_px);
		$display("sound changes %0d, sound program words %0d", c_aud, $countones(pc_seen));
		$display("IRSEEN %h", ir_seen);
		$finish;
	end
end

endmodule
