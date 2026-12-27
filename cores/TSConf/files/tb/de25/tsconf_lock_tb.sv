// SPDX-License-Identifier: GPL-3.0-or-later
// emu, whole (tb/de25/tsconf_lock.sh), built once from upstream's text and once from the DE25-Nano's: the programs of tsconf_lock.py
// run on both Z80s, with random keys, mouse moves, joysticks and menu options and an SD card image. Each 21,845 periods of fclk
// one LOCK line has five sums: the Z80's bus and the SDRAM port, the raw picture, the sound, General Sound with the card's pins and
// the host's requests, and the picture at CE_PIXEL. A sum is taken before fclk's rising edge, where both texts are at rest.
`timescale 1ps/1ps
`ifdef MISTER_DE25
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign outclk_0 = tsconf_lock_tb.clk;
assign outclk_1 = tsconf_lock_tb.clkv;
assign outclk_2 = tsconf_lock_tb.f50;
assign outclk_3 = ~tsconf_lock_tb.clk;
assign locked = tsconf_lock_tb.lock;
endmodule
`else
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1);
assign outclk_0 = tsconf_lock_tb.clk;
assign outclk_1 = tsconf_lock_tb.clkv;
endmodule
// The gated clock, made by the bench in the same step as clk_sys; `ena` must be 1 at its edges and 0 at the other two.
module cyclonev_clkena #(parameter clock_type = "", ena_register_mode = "", ena_register_power_up = "")
	(input wire inclk, input wire ena, output wire enaout, output wire outclk);
assign outclk = tsconf_lock_tb.f17;
assign enaout = ena;
endmodule
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1) (input wire [width-1:0] datain_h, datain_l, input wire outclock, output wire [width-1:0] dataout,
	input wire aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule
// Two ports, each on its clock; a word read while the other port writes it is the old one.
module altsyncram #(parameter wrcontrol_wraddress_reg_b = "", address_reg_b = "", indata_reg_b = "", numwords_a = 2, numwords_b = 2,
	widthad_a = 1, widthad_b = 1, width_a = 1, width_b = 1, width_byteena_a = 1, width_byteena_b = 1, init_file = "",
	clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	intended_device_family = "", lpm_type = "", operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "",
	outdata_reg_b = "", power_up_uninitialized = "", read_during_write_mode_mixed_ports = "", read_during_write_mode_port_a = "",
	read_during_write_mode_port_b = "") (
	input wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b, input wire clock0, clock1, input wire [width_a-1:0] data_a,
	input wire [width_b-1:0] data_b, input wire wren_a, wren_b, output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b,
	input wire aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
	output wire [2:0] eccstatus);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file == "rtl/periph/CMOS.mif") $readmemh("de25/rtl/CMOS.hex", mem);               // tsconf_hex.py: the same contents
	else if (init_file == "rtl/video/video_cram.mif") $readmemh("de25/rtl/video_cram.hex", mem);
	else if (init_file == "rtl/z80/trdos504T_3DXX.mif") $readmemh("dxx.hex", mem);
	else if (init_file != "") begin $display("FAIL contents %s", init_file); $finish; end
end
wire cb = address_reg_b == "CLOCK1" ? clock1 : clock0;
always @(posedge clock0) begin if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end else q_a <= mem[address_a]; end
always @(posedge cb) begin if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end else q_b <= mem[address_b]; end
endmodule
// Timed as snes_fifo_a5 is, so this bench proves nothing about the real scfifo's latency: tsconf_units.sh varies that.
module scfifo #(parameter lpm_width = 8, lpm_widthu = 8, lpm_numwords = 256, lpm_showahead = "OFF", overflow_checking = "ON",
	underflow_checking = "ON", add_ram_output_register = "OFF", intended_device_family = "", lpm_hint = "", lpm_type = "", use_eab = "") (
	input wire clock, input wire [lpm_width-1:0] data, input wire wrreq, rdreq, sclr, output wire [lpm_width-1:0] q, output wire empty,
	output wire full, output wire [lpm_widthu-1:0] usedw);
reg [lpm_width-1:0] m [0:lpm_numwords-1];
reg [lpm_width-1:0] q1 = 0, qh = 0;
reg [lpm_widthu:0] w = 0, r = 0, v = 0;
wire [lpm_widthu:0] rn = rd ? r + 1'd1 : r;
wire rd = rdreq && v != r, wr = wrreq && !full;
assign empty = v == r;
assign usedw = lpm_widthu'(w - r);
assign full = (w - r) == (lpm_widthu+1)'(lpm_numwords);
assign q = lpm_showahead == "ON" ? qh : q1;
always @(posedge clock) begin
	v <= w; qh <= m[rn[lpm_widthu-1:0]]; r <= rn;
	if (wr) begin m[w[lpm_widthu-1:0]] <= data; w <= w + 1'd1; end
	if (rd) q1 <= m[r[lpm_widthu-1:0]];
	if (sclr) begin w <= 0; r <= 0; v <= 0; end
end
endmodule
`endif
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, address_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "") (
	input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
initial if (init_file != "") $readmemh("dxx.hex", mem);
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
always @(posedge clock1) q_b <= mem[address_b];
endmodule

module tsconf_lock_tb;
// ---- the clocks: clk_sys 12 ns, CLK_VIDEO 18, fclk 36, all three rising together; f17 as the DE10's gate gives it, f50 as the PLL
reg clk = 0, clkv = 0, f17 = 0, f50 = 0, c50 = 0, lock = 0;
integer ph = 0;
event   rest, rest3;
always begin
	#3000 ph = ph == 11 ? 0 : ph + 1;
	case (ph)
		0: begin clk = 1; clkv = 1; f17 = 1; f50 = 1; end
		2: begin clk = 0; f17 = 0; end
		3: begin clkv = 0; -> rest3; end
		4: clk = 1;
		6: begin clk = 0; clkv = 1; f50 = 0; end
		7: -> rest3;
		8: clk = 1;
		9: clkv = 0;
		10: clk = 0;
		11: begin -> rest3; -> rest; end
		default: ;
	endcase
end
always #10000 c50 = ~c50;
initial #100000 lock = 1;

reg         ioctl_download = 0, ioctl_wr = 0, sd_buff_wr = 0, sd_ack = 0, img_mounted = 0;
reg  [26:0] ioctl_addr = 0;
reg   [7:0] ioctl_dout = 0, sd_buff_dout = 0, uart_mode = 1;
reg  [15:0] ioctl_index = 0, ps2_mouse_ext = 0;
reg [127:0] status = 1;
reg  [10:0] ps2_key = 0;
reg  [24:0] ps2_mouse = 0;
reg  [31:0] joystick_0 = 0, joystick_1 = 0;
reg  [63:0] img_size = 64'd32768;
reg  [64:0] RTC = 0;
reg  [13:0] sd_buff_addr = 0;
wire [31:0] sd_lba;
wire        sd_rd, sd_wr;
wire  [7:0] sd_buff_din;

wire [15:0] DQ, AL, AR; wire [12:0] A, ARX, ARY; wire [1:0] BA, SL; wire DQML, DQMH, nCS, nCAS, nRAS, nWE, CKE, SCK, TXD, CV;
wire  [7:0] R, G, B; wire HS, VS, DE, CE, LED; reg RXD = 1;
always @(rest) RXD = TXD;                                // what ZiFi sends comes back; the tape input hears it too
emu dut(.CLK_50M(c50), .RESET(1'b0), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .SDRAM_CLK(SCK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA),
	.SDRAM_DQ(DQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE),
	.CLK_VIDEO(CV), .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS), .VGA_DE(DE), .CE_PIXEL(CE), .VGA_SL(SL), .VIDEO_ARX(ARX),
	.VIDEO_ARY(ARY), .AUDIO_L(AL), .AUDIO_R(AR), .LED_USER(LED), .UART_TXD(TXD), .UART_RXD(RXD), .SD_MISO(1'b1));

// ---- the chip: CL2, single words (tsconf_sdram_tb.sv has the strict one). Banks 0 and 1, 8192 rows, 512 columns, full of noise
reg [15:0] mem [0:(1<<23)-1];
reg [12:0] row [0:3];
reg [15:0] d1 = 0, d2 = 0;
reg        r1 = 0, r2 = 0;
integer    m;
initial for (m = 0; m < (1<<23); m = m + 1) mem[m] = 16'((m * 32'h9E3779B1) >> 13);
wire [22:0] ma = {BA[0], row[BA], A[8:0]};
always @(posedge SCK) begin
	r1 <= 0; r2 <= #(9000) r1; d2 <= #(9000) d1;
	if (!nCS) case ({nRAS, nCAS, nWE})
		3'b011: row[BA] <= A;
		3'b101: begin r1 <= 1; d1 <= mem[ma]; end
		3'b100: begin if (!DQML) mem[ma][7:0] <= DQ[7:0]; if (!DQMH) mem[ma][15:8] <= DQ[15:8]; end
		default: ;
	endcase
end
assign DQ = r2 ? d2 : 16'hzzzz;

function [22:0] nx(input [22:0] v); nx = {v[21:0], v[22] ^ v[17]}; endfunction
// ---- the host's side of the card: 64 sectors, a different wait each time
reg   [7:0] disk [0:32767];
integer     h, blocks = 0, wblocks = 0;
reg  [31:0] sb; reg dir;
reg  [22:0] rs = 23'h5A5A5;
initial begin
	for (h = 0; h < 32768; h = h + 1) disk[h] = 8'(h * 7 + (h >> 9) * 29);
	forever begin
		@(rest3);
		if (sd_rd | sd_wr) begin
			dir = sd_wr; sb = sd_lba; rs = nx(nx(nx(rs))); repeat (200 + rs[11:0]) @(rest3);
			sd_ack = 1; repeat (8) @(rest3);
			for (h = 0; h < 512; h = h + 1) begin
				sd_buff_addr = 14'(h); sd_buff_dout = disk[(sb * 512 + h) & 32767];
				if (dir) begin repeat (4) @(rest3); disk[(sb * 512 + h) & 32767] = sd_buff_din; end
				else begin @(rest3); sd_buff_wr = 1; @(rest3); sd_buff_wr = 0; repeat (3) @(rest3); end
			end
			repeat (8) @(rest3); sd_ack = 0; blocks = blocks + 1; if (dir) wblocks = wblocks + 1;
			repeat (40) @(rest3);
		end
	end
end

// ---- sums and counts
reg [63:0] s [0:4];
reg [31:0] cyc = 0; reg go = 0;
integer    m1s = 0, passes = 0, err = 0, i_frm = 0, i_lin = 0, i_dma = 0, dmas = 0, ts = 0, tm = 0, cram = 0, sfile = 0, pix = 0, frames = 0, snd = 0,
           opl = 0, fm = 0, psg = 0, saa = 0, gsn = 0, gsw = 0, gm1 = 0, dosn = 0, rxb = 0, scan = 0, modes = 0, spd = 0, gerr = 0, gspc = -1, j, ces = 0;
reg        m1_d = 0, io_d = 0, vs_d = 0, ia_d = 0, da_d = 0, gm_d = 0, dos_d = 0, ga_d = 0; reg [15:0] al_d = 0, opl_d = 0, fm_d = 0;
reg [14:0] gs_d = 0; reg [7:0] saa_d = 0, psg_d = 0;
initial for (j = 0; j < 5; j = j + 1) s[j] = 64'd1;
task add(input integer k, input [63:0] v); s[k] = ({s[k][62:0], s[k][63]} ^ v) * 64'h9E3779B97F4A7C15; endtask
`define C dut.tsconf
wire io55 = !`C.iorq_n && !`C.wr_n && `C.a == 16'h5555;
always @(posedge clk) if (cyc > 100 && !lock) $display("FAIL lock");
`ifndef MISTER_DE25
always @(posedge clk) if ($time > 1000000 && dut.ce_28m !== (ph == 0)) begin ces = ces + 1; if (ces == 1) $display("FAIL the clock gate's enable, phase %0d", ph); end
`endif
always @(rest) if (go) begin
	cyc = cyc + 1;
	add(0, {`C.a, `C.d, `C.di, `C.m1_n, `C.mreq_n, `C.iorq_n, `C.rd_n, `C.wr_n, `C.int_n, `C.rst_n, `C.dreq, `C.drnw, `C.daddr});
	add(0, {`C.dram_do, `C.dram_docpu, `C.xt_page});
	add(1, {`C.VRED, `C.VGRN, `C.VBLU, `C.VHSYNC, `C.VVSYNC, `C.VGA_HBLANK, `C.VGA_VBLANK, `C.VGA_CEPIX, `C.VGA_HIRES, `C.ts_req, `C.tm_req, `C.video_addr, 11'd0});
	add(2, {`C.SOUND_L, `C.SOUND_R, `C.opl_l, `C.opl_r});
	add(2, {`C.ts_opn_0, `C.ts_opn_1, `C.ts_psg_ch_a_0, `C.ts_psg_ch_b_1, `C.saa_out_l, `C.saa_out_r});
	if (cyc[31:0] % 21845 == 0) $display("LOCK %0d %h %h %h %h %h", cyc / 21845, s[0], s[1], s[2], s[3], s[4]);
	if (m1_d && !`C.m1_n) m1s = m1s + 1;
	if (io55 && !io_d) begin if (`C.d == 8'h5a) passes = passes + 1; else if (err == 0) err = {24'd0, `C.d}; end
	if (`C.intack && !ia_d) case (`C.im2vect) 8'hff: i_frm = i_frm + 1; 8'hfd: i_lin = i_lin + 1; 8'hfb: i_dma = i_dma + 1; default: ; endcase
	if (`C.dma_act && !da_d) dmas = dmas + 1;
	if (`C.ts_next) ts = ts + 1; if (`C.tm_next) tm = tm + 1; if (`C.cram_we) cram = cram + 1; if (`C.sfile_we) sfile = sfile + 1;
	if (`C.VVSYNC && !vs_d) frames = frames + 1;
	if (`C.dos && !dos_d) dosn = dosn + 1;
	if (AL != al_d) snd = snd + 1; if (`C.opl_l != opl_d) opl = opl + 1; if (`C.ts_opn_0 != fm_d) fm = fm + 1; if (`C.gs_a != gs_d) gsn = gsn + 1;
	if (`C.saa_out_l != saa_d) saa = saa + 1; if (`C.ts_psg_ch_a_0 != psg_d) psg = psg + 1;
	if (`C.zifi.fifo_rx_wrreq) rxb = rxb + 1; if (`C.key_scancode != 0 && !`C.wait_start_gluclock) scan = scan + 1;
	modes = modes | (1 << `C.video_top.vconf[2:0]); spd = spd | (1 << {`C.cacheconf[0], `C.turbo});
	m1_d = `C.m1_n; io_d = io55; ia_d = `C.intack; da_d = `C.dma_act; vs_d = `C.VVSYNC; dos_d = `C.dos; al_d = AL; opl_d = `C.opl_l; fm_d = `C.ts_opn_0;
	gs_d = `C.gs_a; saa_d = `C.saa_out_l; psg_d = `C.ts_psg_ch_a_0;
end
always @(rest3) if (go) begin
	add(3, {`C.gs_top.gs.cpu_a_bus, `C.gs_top.gs.cpu_di_bus, `C.gs_top.gs.cpu_do_bus, `C.gs_top.gs.cpu_m1_n, `C.gs_top.gs.cpu_mreq_n, `C.gs_top.gs.cpu_iorq_n,
		`C.gs_top.gs.cpu_rd_n, `C.gs_top.gs.cpu_wr_n, `C.gs_dram_req, `C.gs_dram_ack, `C.gs_dram_addr});
	add(3, {dut.sdclk, dut.sdmosi, dut.sdss, dut.sdmiso, sd_rd, sd_wr, sd_lba[7:0], TXD, LED, `C.gs_do_bus, `C.kbd_port_data, `C.key_scancode, `C.mus_port_data, `C.wait_read, 10'd0});
	if (gm_d && !`C.gs_top.gs.cpu_m1_n) gm1 = gm1 + 1; gm_d = `C.gs_top.gs.cpu_m1_n;
	if (`C.gs_top.gs.cpu_a_bus == 16'(gspc) && !`C.gs_top.gs.cpu_m1_n) gerr = 1;
	if (`C.gs_dram_ack && !`C.gs_dram_rnw) gsw = gsw + 1;
end
always @(negedge CV) if (go) begin
	add(4, {CE, HS, VS, DE, SL, CE ? {R, G, B} : 24'd0, 8'd0, ARX, ARY});
	if (CE && DE && {R, G, B} != 0) pix = pix + 1;
end

integer trc = 0; reg wr_d = 1;
initial void'($value$plusargs("trace=%d", trc));
always @(rest) if (go) begin if (trc > 0 && !`C.iorq_n && !`C.wr_n && wr_d) begin trc = trc - 1; $display("OUT %h %h", `C.a, `C.d); end wr_d = `C.iorq_n | `C.wr_n; end
reg [7:0]  rom [0:65535], gs [0:32767];
string     dir_;
integer    ms = 100, seed = 1, nopulse = 0, n, k, f; reg started = 0; reg [31:0] cs = 0;
reg [22:0] q;
task load(input [15:0] idx, input integer len); begin
	ioctl_index = idx; repeat (20) @(rest3); ioctl_download = 1; repeat (20) @(rest3);
	for (n = 0; n < len; n = n + 1) begin
		ioctl_addr = 27'(n); ioctl_dout = idx == 0 ? rom[n] : gs[n]; ioctl_wr = 1; @(rest3); ioctl_wr = 0; repeat (15) @(rest3);
	end
	repeat (20) @(rest3); ioctl_download = 0; repeat (100) @(rest3);
end endtask
initial begin
	void'($value$plusargs("ms=%d", ms)); void'($value$plusargs("seed=%d", seed)); void'($value$plusargs("nopulse=%d", nopulse)); void'($value$plusargs("gerr=%d", gspc));
	$readmemh("rom.hex", rom); $readmemh("gs.hex", gs);
	q = 23'(seed * 7919 + 77); rom[16'h3fff] = 8'(seed);
	status[62:37] = 26'(seed * 32'h2C9277B5); status[12] = seed[0]; status[0] = nopulse == 0;
	#300000000;                                          // 300 us: this board's SDRAM is started
	load(16'h40, 32768);
	@(rest3); img_mounted = 1; repeat (500) @(rest3); img_mounted = 0;
	load(16'h00, 65536);
	repeat (300) @(rest);
	status[0] = 0; repeat (nopulse != 0 ? 100000 : 3000) @(rest);          // the machine starts here, or after the hold
	for (n = 8'hB1; n < 8'hE8; n = n + 1) cs = {cs[30:0], cs[31]} ^ {24'd0, `C.mc146818a.CMOS.`CMOSMEM[n[7:0]]};
	$display("CMOS %h, reset %b", cs, ~`C.rst_n);
	if (nopulse != 0) begin status[0] = 0; end
	if (!`C.rst_n) begin $display("FAIL the machine does not start"); $finish; end
	@(rest); go = 1;
	for (n = 0; n < ms * 10; n = n + 1) begin            // every 0.1 ms a key, a mouse move or a joystick
		repeat (2800) @(rest); q = nx(nx(nx(nx(nx(q)))));
		case (q[1:0])
			0, 1: begin k = {24'd0, q[9:2]}; if (k == 'h78 || k == 'h14 || k == 'h11 || k == 'h07) k = 'h1c; ps2_key = {~ps2_key[10], q[10], q[11], k[7:0]}; end   // not F11, F12, Ctrl, Alt
			2: begin ps2_mouse = {~ps2_mouse[24], q[22:2], 3'(q[13:11])}; ps2_mouse_ext = {8'd0, q[20:13]}; end
			3: begin joystick_0[7:0] = q[9:2]; joystick_1[7:0] = q[17:10]; end
		endcase
		if (n % 37 == 36) begin status[20:15] = q[7:2]; status[6:3] = q[11:8]; status[14:13] = q[13:12]; end
		if (n % 211 == 210) begin RTC = {~RTC[64], 8'h00, 8'h03, 8'h26, 8'h12, 8'h24, 8'h13, 8'h59, 8'h58}; end
		if (n == ms * 6) begin status[0] = 1; repeat (100) @(rest); status[0] = 0; end                          // the menu's reset, once
	end
	$display("COUNT opcodes %0d passes %0d ints %0d/%0d/%0d DMAs %0d TS %0d TM %0d CRAM %0d SFILE %0d TR-DOS %0d blocks %0d written %0d frames %0d pixels %0d modes %b speeds %b",
		m1s, passes, i_frm, i_lin, i_dma, dmas, ts, tm, cram, sfile, dosn, blocks, wblocks, frames, pix, modes[7:0], spd[7:0]);
	$display("COUNT sound %0d OPL %0d FM %0d PSG %0d SAA %0d GS out %0d, GS opcodes %0d writes %0d, UART bytes %0d, scan codes %0d", snd, opl, fm, psg, saa, gsn, gm1, gsw, rxb, scan);
	if (err != 0) $display("FAIL the program's test %0d", err);
	else if (gerr != 0) $display("FAIL General Sound's RAM test");
	else if (ces != 0) $display("FAIL the clock gate's enable");
	else if (passes * 20 > ms && i_lin > 10 && i_dma > 5 && dmas > 10 && ts > 1000 && tm > 1000 && cram > 60 && sfile > 60 && dosn > 5 && blocks > 2 && wblocks > 0
		&& pix > 100000 && snd > 1000 && opl > 100 && fm > 100 && psg > 20 && saa > 100 && gsn > 100 && gm1 > 10000 && gsw > 1000 && rxb > 3 && scan > 10) $display("PASS");
	else $display("FAIL the program did too little");
	$finish;
end
endmodule
