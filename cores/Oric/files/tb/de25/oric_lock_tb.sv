// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (`emu`) with a host, a DDR memory and stand-ins for hps_io, the PLL and the video chain. oric_lock.sh builds it twice,
// with upstream's text and with this board's, runs both on the same inputs and compares the sums printed here.
`timescale 1ns/1ns
module oric_lock_tb;
`ifdef MISTER_DE25
localparam D = 0;
`else
localparam D = 3;                   // de25_rst_sync lets go this many clocks after its input
`endif
longint N, T0 = 0, T1 = 0;           // +t0, +t1: the clocks to print one by one
reg clk48 = 0; always #10 clk48 = ~clk48;
reg RESET = 1;
wire [15:0] AL, AR; wire [7:0] VR, VG, VB; wire VHS, VVS, LU; wire [1:0] LD;
wire [7:0] dbc, dbe; wire [28:0] da; wire [63:0] dd; wire drd, dwe; reg [63:0] dq = 0; reg dv = 0, dbusy = 0;
wire dclk;
emu dut(.CLK_50M(clk48), .RESET(RESET), .AUDIO_L(AL), .AUDIO_R(AR), .VGA_R(VR), .VGA_G(VG), .VGA_B(VB), .VGA_HS(VHS), .VGA_VS(VVS), .LED_USER(LU), .LED_DISK(LD),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(da), .DDRAM_DOUT(dq), .DDRAM_DOUT_READY(dv), .DDRAM_RD(drd), .DDRAM_DIN(dd), .DDRAM_BE(dbe), .DDRAM_WE(dwe));
wire clk = dclk;

// DDR: 8 MB, one word at a time
reg [63:0] mem [0:1048575]; reg [19:0] ra; int lat = 0; reg [31:0] lf = 32'h1234567;
always @(posedge clk) begin
	lf <= {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]};
	dv <= 0; dbusy <= lat == 0 && !(drd && !dbusy) && lf[2:0] == 0;
	if (!dbusy && dwe) mem[da[19:0]] <= dd;
	if (!dbusy && drd) begin ra <= da[19:0]; lat <= 4 + lf[7:3]; end
	if (lat == 1) begin dq <= mem[ra]; dv <= 1; end
	if (lat != 0) lat <= lat - 1;
end

// the sums: the memory bus, the picture, the sound, the disks, the DDR. While a loader or the clear has the RAM the ULA reads old bytes there
// and a blank here (de25/NOTES.md, "Block RAM"): the colours and the ULA's font address are left out from then to the next frame.
reg [63:0] h[5]; longint n = 0; reg vmask = 1, ovs = 0; reg [15:0] oal = 0; reg [2:0] om = 0; reg ot = 0;
int frames = 0, f60 = 0, ln = 0, snd = 0, modes = 0, rds = 0, wrs = 0, ddw = 0, ddr = 0, tap = 0, wes = 0, segs = 0, bytes = 0, pix = 0, snas = 0; reg ota = 0, osn = 0;
reg [3:0] ord = 0, owr = 0;
function [63:0] mix(input [63:0] a, input [63:0] b); mix = (a ^ b) * 64'h9E3779B97F4A7C15; mix = mix ^ (mix >> 29); endfunction
wire load = dut.reset | dut.snap_active | dut.tap_active;
initial for (int i = 0; i < 5; i++) h[i] = 1;
always @(negedge clk) begin
	n <= n + 1;
	if (n == 40 + D) RESET <= 0;
	vmask <= load | (vmask & ~(ovs & ~dut.vs)); ovs <= dut.vs;
	if (n > 100) begin
		h[0] = mix(h[0], {vmask ? 16'd0 : dut.ram_ad, dut.ram_d, dut.ram_we, dut.bios_addr[13:0], dut.reset, dut.tap_active, dut.snap_active, dut.spram_we, dut.spram_we ? {dut.spram_addr, dut.spram_d} : 24'd0});
		h[1] = mix(h[1], {vmask ? 3'd0 : {dut.r, dut.g, dut.b}, dut.hs, dut.vs, dut.HBlank, dut.VBlank, dut.clk_pix, VHS, VVS, vmask ? 24'd0 : {VR, VG, VB}});
		h[2] = mix(h[2], {AL, AR, dut.tape_in, dut.cas_relay});
		h[3] = mix(h[3], {dut.sd_rd, dut.sd_wr, dut.sd_rd[0] | dut.sd_wr[0] ? dut.sd_lba[0] : 32'd0, LD, LU, dut.hps_io.strobe ? dut.sd_buff_din[0] : 8'd0});
		h[4] = mix(h[4], {drd, dwe, drd | dwe ? da : 29'd0, 1'b0}); if (dwe) h[4] = mix(h[4], dd);
		ln <= ln + 1;
		if (ovs & ~dut.vs) begin frames++; if (ln > 380000 && ln < 420000) f60++; ln <= 0; end
		if (AL != oal) snd++; oal <= AL;
		if (dut.ula_snap_mode_q != om) modes++; om <= dut.ula_snap_mode_q;
		if (|(dut.sd_rd & ~ord)) rds++; if (|(dut.sd_wr & ~owr)) wrs++; ord <= dut.sd_rd; owr <= dut.sd_wr;
		if (dwe & ~dbusy) ddw++; if (drd & ~dbusy) ddr++;
		if (dut.tape_in != ot) tap++; ot <= dut.tape_in;
		if (dut.ram_we) wes++; if (dut.tap_active & ~ota) segs++; ota <= dut.tap_active; if (dut.snap_active & ~osn) snas++; osn <= dut.snap_active;
		if (dut.tap_byte_consume) bytes++; if (!vmask && (dut.r | dut.g | dut.b)) pix++;
	end
	if (n >= T0 && n < T1) $display("T %0d ad %h d %h we %b bios %h rst %b tap %b snap %b spram %b %h %h q %h rgb %b%b%b sync %b%b al %h", n, dut.ram_ad, dut.ram_d, dut.ram_we,
		dut.bios_addr[13:0], dut.reset, dut.tap_active, dut.snap_active, dut.spram_we, dut.spram_addr, dut.spram_d, dut.ram_q, dut.r, dut.g, dut.b, dut.hs, dut.vs, AL);
	if (n[17:0] == 0 && n > 0) $display("%0d bus %h picture %h sound %h disk %h ddr %h", n, h[0], h[1], h[2], h[3], h[4]);
	if (n == N) begin
		$display("SUMS %h %h %h %h %h", h[0], h[1], h[2], h[3], h[4]);
		$display("COUNT frames %0d hz60 %0d modes %0d sound %0d writes %0d pixels %0d diskreads %0d diskwrites %0d ddrwrites %0d ddrreads %0d tapeedges %0d segments %0d bytes %0d snapshots %0d",
			frames, f60, modes, snd, wes, pix, rds, wrs, ddw, ddr, tap, segs, bytes, snas);
		$finish;
	end
end
initial begin
	if (!$value$plusargs("n=%d", N)) N = 2000000;
	void'($value$plusargs("t0=%d", T0)); void'($value$plusargs("t1=%d", T1));
	for (int i = 0; i < 1048576; i++) mem[i] = 0;
end
endmodule

module pll(input wire refclk, input wire rst, output reg outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
`ifdef MISTER_DE25
localparam D = 0;
`else
localparam D = 3;
`endif
reg [7:0] c = 0;
initial outclk_0 = 0;
always @(posedge refclk) outclk_0 = ~outclk_0;
always @(negedge outclk_0) if (c != 20 + D) c <= c + 1'd1;
assign outclk_1 = refclk, outclk_2 = 1'b0, locked = c == 20 + D;
endmodule

// The host: status bits by +status, a BIOS (+bios), a disk, a tape, keys, joysticks, a savestate and its way back.
module hps_io #(parameter CONF_STR = "", VDNUM = 1) (
	input wire clk_sys, inout wire [45:0] HPS_BUS, output reg [10:0] ps2_key, output reg [31:0] joystick_0, joystick_1, output wire [1:0] buttons,
	output wire forced_scandoubler, output reg [127:0] status, input wire [15:0] status_menumask,
	input wire [31:0] sd_lba[VDNUM], input wire [VDNUM-1:0] sd_rd, sd_wr, output reg [VDNUM-1:0] sd_ack, output reg [8:0] sd_buff_addr,
	output reg [7:0] sd_buff_dout, input wire [7:0] sd_buff_din[VDNUM], output reg sd_buff_wr, output reg [VDNUM-1:0] img_mounted, output reg [31:0] img_size,
	output wire img_readonly, output reg ioctl_wr, output reg [24:0] ioctl_addr, output reg [7:0] ioctl_dout, output reg ioctl_download, output reg [7:0] ioctl_index,
	input wire info_req, input wire [7:0] info, inout wire [21:0] gamma_bus);
reg [7:0] disk [0:262143], tape [0:16383], rom [0:16383];
int DS, TS, BIOS, n = 0, w = 0, gap = 20000; reg [31:0] l = 32'hACE1; reg strobe = 0;
reg [7:0] codes [0:15] = '{8'h1c, 8'h32, 8'h21, 8'h23, 8'h24, 8'h2b, 8'h34, 8'h33, 8'h43, 8'h3b, 8'h29, 8'h12, 8'h5a, 8'h16, 8'h45, 8'h66};
assign buttons = 0, forced_scandoubler = 0, img_readonly = 0;
initial begin
	{ps2_key, joystick_0, joystick_1, sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr, img_mounted, img_size, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_download, ioctl_index} = 0;
	$readmemh("disk.hex", disk); $readmemh("tape.hex", tape); $readmemh("rom.hex", rom);
	if (!$value$plusargs("status=%h", status)) status = 0;
	if (!$value$plusargs("disk=%d", DS)) DS = 0;
	if (!$value$plusargs("tape=%d", TS)) TS = 0;
	if (!$value$plusargs("bios=%d", BIOS)) BIOS = 0;
end
task key(input press, input [7:0] c); ps2_key <= {~ps2_key[10], press, 1'b0, c}; endtask
int fb = -1, fe = 0; reg [7:0] fi = 0;
int s = 0, u, k; reg dir;
always @(posedge clk_sys) begin
	n <= n + 1; l <= {l[30:0], l[31] ^ l[21] ^ l[1] ^ l[0]};
	ioctl_wr <= 0; sd_buff_wr <= 0; strobe <= 0;
	if (n == 1000 && BIOS != 0) begin fb <= 0; fe <= 16384; fi <= 2; end
	if (n == 1000000) begin fb <= 0; fe <= TS; fi <= 1; end
	if (fb >= 0) begin                      // one byte in seven clocks, as the mailbox sends them
		w <= w == 6 ? 0 : w + 1; ioctl_download <= 1; ioctl_index <= fi;
		if (w == 3) begin ioctl_addr <= fb; ioctl_dout <= fi == 2 ? rom[fb] : tape[fb]; ioctl_wr <= 1; end
		if (w == 6) begin if (fb == fe - 1) begin fb <= -1; ioctl_download <= 0; end else fb <= fb + 1; end
	end
	if (n == 140000) begin img_mounted <= 1; img_size <= DS; end
	if (n == 140100) img_mounted <= 0;
	if (n >= 12000000 && n <= 12000010) begin if (n == 12000000) key(1, 8'h05); if (n == 12000010) key(0, 8'h05); end       // F1: save
	else if (n >= 16000000 && n <= 16000010) begin if (n == 16000000) key(1, 8'h03); if (n == 16000010) key(0, 8'h03); end  // F5: load
	else if (n >= 20000000 && n <= 20050000) begin if (n == 20000000) key(1, 8'h09); if (n == 20050000) key(0, 8'h09); end  // F10: NMI
	else if (n > 400000 && gap == 0) begin key(l[20], codes[l[19:16]]); joystick_0 <= l[9:5]; joystick_1 <= l[14:10]; end
	gap <= gap == 0 ? 20000 + l[15:0] : gap - 1;
	case (s)
		0: if (|sd_rd | |sd_wr) begin dir <= |sd_wr; u <= sd_rd[0] | sd_wr[0] ? 0 : 1; s <= 1; k <= 0; end
		1: begin k <= k + 1; if (k == 300) begin sd_ack[u] <= 1; s <= 2; k <= 0; end end
		2: begin
			k <= k + 1;
			if (k[1:0] == 0) begin sd_buff_addr <= k[10:2]; sd_buff_dout <= disk[(sd_lba[u][8:0]*512 + k[10:2]) & 262143]; end
			if (k[1:0] == 2 && !dir) sd_buff_wr <= 1;
			if (k[1:0] == 2 && dir) strobe <= 1;
			if (k[1:0] == 3 && dir) disk[(sd_lba[u][8:0]*512 + k[10:2]) & 262143] <= sd_buff_din[u];
			if (k == 2047) begin s <= 3; k <= 0; end
		end
		3: begin k <= k + 1; if (k == 10) sd_ack <= 0; if (k == 100) s <= 0; end
	endcase
end
endmodule

module video_freak(input wire CLK_VIDEO, CE_PIXEL, VGA_VS, input wire [11:0] HDMI_WIDTH, HDMI_HEIGHT, output wire VGA_DE, output wire [12:0] VIDEO_ARX, VIDEO_ARY,
	input wire VGA_DE_IN, input wire [11:0] ARX, ARY, CROP_SIZE, input wire [4:0] CROP_OFF, input wire [2:0] SCALE);
assign VGA_DE = VGA_DE_IN, VIDEO_ARX = ARX, VIDEO_ARY = ARY;
endmodule

module video_mixer #(parameter LINE_LENGTH = 0, HALF_DEPTH = 0, GAMMA = 0) (input wire CLK_VIDEO, output wire CE_PIXEL, input wire ce_pix, scandoubler, hq2x,
	inout wire [21:0] gamma_bus, input wire [3:0] R, G, B, input wire HSync, VSync, HBlank, VBlank, HDMI_FREEZE, output wire freeze_sync,
	output reg [7:0] VGA_R, VGA_G, VGA_B, output reg VGA_VS, VGA_HS, VGA_DE);
assign CE_PIXEL = ce_pix, freeze_sync = 0;
always @(posedge CLK_VIDEO) if (ce_pix) begin {VGA_R, VGA_G, VGA_B} <= {R, R, G, G, B, B}; {VGA_HS, VGA_VS, VGA_DE} <= {HSync, VSync, ~(HBlank | VBlank)}; end
endmodule

`ifdef MISTER_DE25
// The single-port block RAM: in the clock after a write its output is no byte of the RAM but a mode attribute, the worst for the ULA
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a, output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1]; reg [7:0] x = 0;
initial for (int i = 0; i < numwords_a; i++) mem[i] = 0;
always @(posedge clock0) begin x <= x + 8'd37; if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? {5'b00011, x[7:5]} : mem[address_a]; end
endmodule
`else
module ltc2308_tape(input wire reset, input wire clk, inout wire [3:0] ADC_BUS, output wire dout, active); assign dout = 0, active = 0; endmodule
// rtl/apple2_disk/dpram.vhd: two ports, each reads its own new byte
module dpram #(parameter addr_width_g = 8, data_width_g = 8) (input wire clock_a, clock_b, wren_a, wren_b, input wire [addr_width_g-1:0] address_a, address_b,
	input wire [data_width_g-1:0] data_a, data_b, output reg [data_width_g-1:0] q_a, q_b);
reg [data_width_g-1:0] m [0:2**addr_width_g-1];
always @(posedge clock_a) begin
	if (wren_a) m[address_a] <= data_a; if (wren_b) m[address_b] <= data_b;
	q_a <= wren_a ? data_a : m[address_a]; q_b <= wren_b ? data_b : m[address_b];
end
endmodule
`endif
