// SPDX-License-Identifier: GPL-3.0-or-later
// One machine of tb/de25/fm7_lock_tb.sv, wired as FM-7_MiSTer.sv wires it. Included twice: `SIDE is the module's name and
// `M(x) gives module x of this side. The SDRAM is a plain memory with v2.1's handshake, so that both sides wait the same time.
module `SIDE
(
	input  wire        clk, resetn, av, fm8, tape_normal, rewind,
	input  wire  [1:0] bootrom,
	input  wire [10:0] ps2,
	input  wire  [1:0] img_mounted, sd_ack,
	input  wire [63:0] img_size,
	input  wire  [8:0] sd_buff_addr,
	input  wire  [7:0] sd_buff_dout,
	input  wire        sd_buff_wr,
	output wire [31:0] sd_lba0,
	output wire  [1:0] sd_rd, sd_wr,
	output wire  [7:0] sd_din,
	output wire        hblank, vblank, hsync, vsync, ce_pix, caps, buzzer, motor, turbo, cin, playing, tape_rd,
	output wire  [2:0] grb,
	output wire [23:0] rgb,
	output wire  [9:0] psg,
	output wire signed [15:0] fm,
	output wire [24:0] tape_addr,
	output wire [31:0] tape_pos
);

wire [16:0] kanji_addr;
wire        kanji_rd, kanji_gnt, kanji_ready;
wire [24:0] sda;
wire        sdr;
reg         ready = 1'b1;
reg  [15:0] q = 16'd0;
wire  [2:0] idx [2];
wire [31:0] lba [2];
wire  [7:0] din [2];
assign idx[0] = 3'd0;
assign idx[1] = 3'd0;
assign sd_lba0 = lba[0];
assign sd_din  = din[0];

reg tape_3x = 1'b1;
always @(posedge clk) if (~playing) tape_3x <= ~tape_normal;

`M(core) u_core
(
	.RESETn(resetn), .CLKSYS(clk), .HBLANK(hblank), .VBLANK(vblank), .HSync(hsync), .VSync(vsync), .ce_pix(ce_pix),
	.grb(grb), .rgb(rgb), .ps2_key(ps2), .kbd_caps(caps), .joystick_0(6'd0), .joystick_1(6'd0), .joykey_pad(12'd0),
	.joykey_en(1'b0), .cin(cin), .motor(motor), .tape_turbo(playing & tape_3x), .turbo_on(turbo), .SVIDEOCLK(),
	.psg_snd(psg), .fm_snd(fm), .buzzer(buzzer), .bootrom_sel(bootrom), .machine_av(av), .machine_fm8(fm8),
	.KANJI_ADDR(kanji_addr), .KANJI_RD(kanji_rd), .KANJI_GNT(kanji_gnt), .KANJI_READY(kanji_ready), .KANJI_DATA(q),
	.img_mounted(img_mounted), .img_readonly(1'b0), .img_size(img_size), .disk_index(idx), .sd_lba(lba), .sd_rd(sd_rd),
	.sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(din),
	.sd_buff_wr(sd_buff_wr), .LD_M151_WR(1'b0), .LD_M152_WR(1'b0), .LD_M153_WR(1'b0), .LD_M154_WR(1'b0),
	.LD_ADDR(15'd0), .LD_DATA(8'd0)
);

`M(t77_decode) u_t77
(
	.CLKSYS(clk), .start(motor), .data(q), .data_stb(ready), .sdram_addr(tape_addr), .sdram_rd(tape_rd), .sout(cin),
	.rewind(rewind), .fast(turbo), .image_size(25'd262144), .eot(), .playing(playing), .position(tape_pos)
);

`M(SDRAM_MUX) u_mux
(
	.CLKSYS(clk), .DL_WR(1'b0), .DL_ADDR(25'd0), .DL_DATA(8'd0), .TAPE_ADDR(tape_addr), .TAPE_RD(tape_rd), .TAPE_READY(),
	.KANJI_ADDR({8'h20, kanji_addr}), .KANJI_RD(kanji_rd), .KANJI_GNT(kanji_gnt), .KANJI_READY(kanji_ready),
	.ROMSET_ADDR(25'd0), .ROMSET_RD(1'b0), .ROMSET_GNT(), .ROMSET_READY(),
	.SD_ADDR(sda), .SD_DIN(), .SD_WE(), .SD_RD(sdr), .SD_READY(ready), .SD_DOUT(q), .SD_DOUT_OUT()
);

// 16 bits per word address: a tape of leader pulses and pseudo-random lengths, and kanji bytes
function automatic [15:0] word(input [24:0] a);
	reg [31:0] h;
	h = {7'd0, a[24:1], 1'b0} * 32'h9E3779B1;
	if (a[24:23] != 2'd0) word = h[31:16];
	else word = {a[12] ? {2'b00, h[31:27], 1'b1} : 8'h1A, a[1], 7'd0};    // low byte: level and the length's high bits
endfunction
reg       old = 1'b0;
reg [2:0] n = 3'd0;
always @(posedge clk) begin
	old <= sdr;
	if (sdr & ~old) begin ready <= 1'b0; n <= 3'd6; q <= word(sda); end
	else if (n != 3'd0) begin n <= n - 3'd1; if (n == 3'd1) ready <= 1'b1; end
end

endmodule
