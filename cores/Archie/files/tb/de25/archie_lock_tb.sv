// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/archie_lock.sh: archimedes_top on a memory with sdram.v's bus manners and a random latency, a keyboard, joysticks
// and a disk host that write at random. Prints a hash of the buses, picture, sound and ports every 65536 clocks.
`timescale 1ns/1ps
module lock_tb;
integer clocks = 1000000; integer seed = 1;
reg clk = 0; always #11.904 clk = ~clk;
reg vclk = 0; always #10.416 vclk = ~vclk;
reg rst = 1, vrst = 1;
wire cyc, stb, we; wire [3:0] sel; wire [2:0] cti; wire [23:2] adr; wire [31:0] dw; reg [31:0] dr = 0; reg ack = 0;
wire hs, vs, de, mono; wire [3:0] r, g, b; wire [1:0] selpix, base, pol; wire i2d, i2c, fl, hl;
wire [31:0] lba; wire [1:0] srd, swr; wire [15:0] sdin, iderd, al, ar; wire [5:0] idereq; wire [7:0] kd; wire ks;
reg [2:0] pc = 0; reg ce = 0, cev = 0; reg [5:0] ac = 0; reg cea = 0; reg [7:0] kin = 0; reg kst = 0; reg [4:0] j0 = 31, j1 = 31;
reg [4:0] iadr = 0; reg iwr = 0, ird = 0; reg [15:0] iwd = 0; reg i2in = 1; reg [1:0] mnt = 0;
archimedes_top #(42000000) t(.CLKCPU_I(clk), .CLKPIX_I(vclk), .CEPIX_I(ce), .CEVID_I(cev), .SELPIX_O(selpix), .HIRES_MONO_O(mono),
	.CLKAUD_I(clk), .CEAUD_I(cea), .RESET_I(rst), .RESET_VIDEO_I(vrst), .RESET_VIDEO_CPU_I(rst), .RESET_COMMAND_I(vrst),
	.MEM_CYC_O(cyc), .MEM_STB_O(stb), .MEM_WE_O(we), .MEM_ACK_I(ack), .MEM_ERR_I(1'b0), .MEM_RTY_I(1'b0), .MEM_SEL_O(sel), .MEM_CTI_O(cti),
	.MEM_ADDR_O(adr), .MEM_DAT_I(dr), .MEM_DAT_O(dw), .HSYNC(hs), .VSYNC(vs), .VIDEO_R(r), .VIDEO_G(g), .VIDEO_B(b), .VIDEO_EN(de),
	.VIDBASECLK_O(base), .VIDSYNCPOL_O(pol), .I2C_DOUT(i2d), .I2C_DIN(i2in), .I2C_CLOCK(i2c), .fdd_led(fl), .hdd_led(hl),
	.img_mounted(mnt), .img_wp(1'b0), .img_size(32'd819200), .sd_lba(lba), .sd_rd(srd), .sd_wr(swr), .sd_ack(1'b0), .sd_buff_addr(8'd0),
	.sd_buff_dout(16'd0), .sd_buff_din(sdin), .sd_buff_wr(1'b0), .ide_req(idereq), .ide_address(iadr), .ide_write(iwr),
	.ide_writedata(iwd), .ide_read(ird), .ide_readdata(iderd), .KBD_OUT_DATA(kd), .KBD_OUT_STROBE(ks), .KBD_IN_DATA(kin), .KBD_IN_STROBE(kst),
	.JOYSTICK0(j0), .JOYSTICK1(j1), .AUDIO_L(al), .AUDIO_R(ar));

// ---- memory: as rtl/sdram.v seen from clk: an ack for each word of a burst from any word of its line, or for a write
reg [31:0] ram [0:(1<<22)-1];
reg [31:0] rnd = 1;                       // the bench's own generator, the same in both builds
function [31:0] step(input [31:0] x); reg [31:0] y; begin y = x ^ (x << 13); y = y ^ (y >> 17); step = y ^ (y << 5); end endfunction
reg busy = 0, reqd = 0, fin = 0; reg [3:0] lat = 0; reg [23:2] la = 0; reg [1:0] word = 0;
wire req = stb & cyc & ~ack;
always @(posedge clk) begin
	rnd <= step(rnd);
	reqd <= req; fin <= 0;
	if (req & ~reqd & ~busy) begin busy <= 1; lat <= 2 + (rnd[10:8] == 0 ? rnd[3:0] % 10 : rnd[0]); la <= adr; end
	else if (busy) begin
		lat <= lat - 1'd1;
		if (lat == 1) begin
			busy <= 0; fin <= 1;
			if (stb & cyc & we) for (int i = 0; i < 4; i++) if (sel[i]) ram[adr][i*8 +: 8] <= dw[i*8 +: 8];
		end
	end
	ack <= 0;
	if (word != 0) word <= word + 1'd1;
	if (stb & cyc) begin
		if (fin & ~ack) begin dr <= ram[la]; word <= 1; ack <= 1; end
		if (word != 0) begin dr <= ram[{la[23:4], la[3:2] + word}]; ack <= 1; end
	end
	else word <= 0;
end

// ---- the other inputs
reg [31:0] rs = 77; integer nk = 0;
always @(posedge clk) begin
	rs <= step(rs);
	ac <= (ac == 41) ? 6'd0 : ac + 1'd1; cea <= ac == 0;
	kst <= 0; iwr <= 0; ird <= 0;
	if (rs[14:0] == 5) begin kst <= 1; kin <= rs[27:20]; nk <= nk + 1; end
	if (rs[15:0] == 9) begin j0 <= rs[20:16]; j1 <= rs[25:21]; i2in <= rs[26]; end
	if (rs[8:0] == 3) begin iadr <= {1'b0, rs[15:12]}; iwd <= rs[31:16]; iwr <= rs[10]; ird <= ~rs[10]; end
end
always @(posedge vclk) begin
	pc <= (pc == (mono ? 3 : 2)) ? 3'd0 : pc + 1'd1;
	ce <= mono | (pc == 0); cev <= pc == 0;
end

// ---- the hash, and how much was reached
reg [63:0] h = 1, hv = 1;
function [63:0] mix(input [63:0] a, input [63:0] v); mix = ((a ^ v) * 64'h9E3779B97F4A7C15) ^ (a >> 29); endfunction
integer n = 0, nr = 0, nw = 0, nirq = 0, nvs = 0, nsnd = 0, naud = 0, ncur = 0, nide = 0, nabt = 0, npix = 0, nkb = 0, nvid = 0;
reg irqd = 0, vsd = 0, ksd = 0; reg [15:0] ald = 0; reg [5:0] idq = 0;
always @(posedge clk) begin
	h <= mix(mix(h, {t.cpu_address, t.cpu_dat_o}), {t.cpu_stb && t.cpu_ack && !t.cpu_we ? t.cpu_dat_i : 32'd0, cyc, stb, we, sel, adr,
		t.cpu_cyc, t.cpu_we, t.cpu_irq}) ^ {al, ar, idereq, kd, ks, i2d, i2c, fl, hl, srd, swr, iderd[5:0], pol, base};
	n <= n + 1;
	if (ack && !we) nr <= nr + 1; if (ack && we) nw <= nw + 1;
	irqd <= t.cpu_irq; if (t.cpu_irq & ~irqd) nirq <= nirq + 1;
	ald <= al; if (al != ald) naud <= naud + 1;
	if (t.snd_ack) nsnd <= nsnd + 1; if (t.cur_ack) ncur <= ncur + 1; if (t.vid_ack) nvid <= nvid + 1;
	if (t.cpu_err) nabt <= nabt + 1; ksd <= ks; if (ks & ~ksd) nkb <= nkb + 1;
	idq <= idereq; if (idereq != idq) nide <= nide + 1;
	if (n % 65536 == 65535) $display("H %0d %h %h pc %h", n / 65536, h, hv, t.cpu_address);
	if (n == clocks) begin
		$display("N reads %0d writes %0d irqs %0d frames %0d pixels %0d video %0d cursor %0d sound %0d audio %0d aborts %0d ide %0d keys %0d/%0d",
			nr, nw, nirq, nvs, npix, nvid, ncur, nsnd, naud, nabt, nide, nk, nkb);
		$display("END"); $finish;
	end
end
always @(posedge vclk) begin
	hv <= mix(hv, {40'd0, selpix, mono, base, hs, vs, de, r, g, b, cev, 3'd0});
	vsd <= vs; if (vs & ~vsd) nvs <= nvs + 1; if (ce & de & ({r, g, b} != 0)) npix <= npix + 1;
end
string f;
initial begin
	void'($value$plusargs("clocks=%d", clocks)); void'($value$plusargs("seed=%d", seed)); void'($value$plusargs("rom=%s", f));
	rnd = seed * 32'h9E3779B1 + 1; rs = seed * 32'h7F4A7C15 + 3;
	for (int i = 0; i < 1 << 22; i++) ram[i] = i * 32'h9E3779B1 ^ (i >> 3);
	$readmemh(f, ram, 1 << 20);
	#500 @(posedge clk) #1 rst = 0; @(posedge vclk) #1 vrst = 0;
	#2000 @(posedge clk) #1 mnt = 3; repeat (4) @(posedge clk); #1 mnt = 0;
end
endmodule
