// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/sgb_emu.sh's bench: the DE25 build's whole emu (SGB.sv) but hps_io, on the strict SDRAM chip. Three files are
// downloaded, both CPUs run; each BIOS byte and each cartridge byte is checked on the clock edge the core takes it.
`timescale 1ps/1ps

// SGB.sv's hps_io: the bench drives the outputs
module hps_io #(parameter CONF_STR = "", WIDE = 0) (
	input wire clk_sys, inout wire [383:0] HPS_BUS, output wire [1:0] buttons, output wire forced_scandoubler, input wire new_vmode,
	output wire [12:0] joystick_0, joystick_1, joystick_2, joystick_3, joystick_4, output wire [24:0] ps2_mouse, output wire [10:0] ps2_key,
	output reg [63:0] status, input wire [15:0] status_menumask, input wire [63:0] status_in, input wire status_set,
	output reg [24:0] ioctl_addr, output reg [15:0] ioctl_dout, output reg ioctl_wr, ioctl_download, output reg [7:0] ioctl_index,
	input wire [31:0] sd_lba [1], input wire sd_rd, sd_wr, output wire sd_ack, output wire [7:0] sd_buff_addr, output wire [15:0] sd_buff_dout,
	input wire [15:0] sd_buff_din [1], output wire sd_buff_wr, img_mounted, img_readonly, output wire [63:0] img_size, output wire [32:0] TIMESTAMP,
	inout wire [21:0] gamma_bus, inout wire [35:0] EXT_BUS);
assign {buttons, forced_scandoubler, joystick_0, joystick_1, joystick_2, joystick_3, joystick_4, ps2_mouse, ps2_key, sd_ack, sd_buff_addr,
	sd_buff_dout, sd_buff_wr, img_mounted, img_readonly, img_size, TIMESTAMP} = '0;
assign gamma_bus[20:0] = '0; assign EXT_BUS[31:16] = '0; assign EXT_BUS[35:33] = '0;
initial begin status = 0; ioctl_addr = 0; ioctl_dout = 0; ioctl_wr = 0; ioctl_download = 0; ioctl_index = 0; end
endmodule

module sgb_emu_tb;
int unsigned US = 6000, SEED = 1, SPEED = 0;
string f_bios, f_rom, f_boot;
reg [7:0] bios [0:32767], rom [0:32767], boot [0:255];
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, rstn = 1; initial begin #400000 rstn = 0; #2000000 rst = 0; end

wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ;
wire vclk, hs, vs, de, cep; wire [7:0] r, g, b; wire [15:0] al, ar;
wire dclk, drd, dwe; wire [7:0] dbc; wire [28:0] dad; reg [63:0] dq64 = 0; reg drdy = 0; int unsigned dcnt = 0, nddr = 0;
emu emu (.CLK_50M(clk50), .PLL_REFCLK(1'b0), .PLL_REFRST(rstn), .PLL_UPCLK(1'b0), .PLL_UPLOCKED(1'b1), .RESET(rst), .HPS_BUS(),
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DOUT(dq64), .DDRAM_DOUT_READY(drdy), .DDRAM_RD(drd), .DDRAM_WE(dwe),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
always @(posedge dclk) begin drdy <= dcnt != 0; if (dcnt != 0) dcnt <= dcnt - 1; if (drd) begin dcnt <= dbc; nddr++; end end

// de25/core_up and vid_mhz's phases; the chip's clock pin 1 ns after the FPGA's
reg cc = 0; always @(CK) cc <= #1000 CK;
sgb_sdram_model #(.TCK(11640)) chip (.clk(cc), .a(A), .ba(BA), .ncs(CS), .nras(RAS), .ncas(CAS), .nwe(WE), .dqml(ML), .dqmh(MH), .dq(DQ));

wire clk = emu.clk_sys;
task automatic load(input [7:0] idx, input int n, input int which);
	@(posedge clk); emu.hps_io.ioctl_index <= idx; emu.hps_io.ioctl_download <= 1; repeat (12) @(posedge clk);
	for (int i = 0; i < n; i += 2) begin
		emu.hps_io.ioctl_addr <= i; emu.hps_io.ioctl_wr <= 1;
		emu.hps_io.ioctl_dout <= which == 0 ? {bios[i+1], bios[i]} : which == 1 ? {rom[i+1], rom[i]} : {boot[i+1], boot[i]};
		@(posedge clk); emu.hps_io.ioctl_wr <= 0; repeat (5) @(posedge clk);
	end
	emu.hps_io.ioctl_download <= 0; repeat (20) @(posedge clk);
endtask

// ---- the checks, at the edges the core latches on
int unsigned n_cpu = 0, n_dma = 0, n_gb = 0, e_s = 0, e_g = 0, n_vid = 0, n_aud = 0, n_wv = 0, n_fast = 0; longint cyc = 0; reg run = 0;
wire snes_take = emu.main.SYSCLKF_CE & ~emu.main.ROMSEL_N & ~emu.main.CPURD_N & emu.RESET_N;
wire [14:0] sa = emu.main.CA[14:0];
reg rd_ok = 0; reg [22:0] ga = 0; int unsigned last_f = 0;
always @(posedge clk) begin
	cyc <= cyc + 1;
	if (run) begin
		if (emu.main.SYSCLKF_CE) begin last_f <= cyc[31:0]; if (cyc[31:0] - last_f == 6) n_fast <= n_fast + 1; end
		if (snes_take) begin
			if (emu.main.PAWR_N) n_cpu <= n_cpu + 1; else n_dma <= n_dma + 1;
			if (emu.ROM_Q[7:0] !== bios[sa]) begin e_s <= e_s + 1; if (e_s < 6) $display("BIOS byte %h: %h, not %h at %0t", emu.main.CA, emu.ROM_Q[7:0], bios[sa], $time); end
		end
		// GBse takes the opcode one ce after the strobe has risen
		if (emu.main.SGBMap.gb_clk_en) begin
			rd_ok <= emu.GB_ROM_RD; ga <= emu.GB_ROM_ADDR;
			if (emu.GB_ROM_RD && !(rd_ok && ga != emu.GB_ROM_ADDR)) begin
				n_gb <= n_gb + 1;
				if (emu.GB_ROM_Q !== rom[emu.GB_ROM_ADDR[14:0]]) begin e_g <= e_g + 1; if (e_g < 6) $display("cartridge byte %h: %h, not %h at %0t", emu.GB_ROM_ADDR, emu.GB_ROM_Q, rom[emu.GB_ROM_ADDR[14:0]], $time); end
			end
		end
		if (~emu.VRAM1_WE_N) n_wv <= n_wv + 1;
	end
end
int unsigned n_hs = 0; reg hs_d = 0; always @(posedge vclk) if (cep) begin hs_d <= hs; if (hs & ~hs_d) n_hs <= n_hs + 1; end
reg [15:0] al_d = 0; always @(posedge clk) begin al_d <= emu.GB_AUDIO_L; if (emu.GB_AUDIO_L != al_d) n_aud <= n_aud + 1; end

int early;
initial begin
	void'($value$plusargs("us=%d", US)); void'($value$plusargs("speed=%d", SPEED));
	void'($value$plusargs("bios=%s", f_bios)); void'($value$plusargs("rom=%s", f_rom)); void'($value$plusargs("boot=%s", f_boot));
	$readmemh(f_bios, bios); $readmemh(f_rom, rom); $readmemh(f_boot, boot);
	// the command pins power up at 0, a LOAD MODE at the chip's first clock edge; the sequence at 200 us is what counts
	#100000000; early = chip.n_mode; chip.n_mode = 0;
	#160000000;
	emu.hps_io.status[29:28] = SPEED[1:0];
	load(8'h05, 256, 2); load(8'h01, 32768, 1); load(8'h04, 32768, 0);
	wait (emu.RESET_N); run = 1;
	$display("running at %0t ps", $time);
	#(US * 500000); emu.hps_io.status[14] = 1; // PAL in play: no reset, no wrong byte
	#(US * 500000);
	$display("%0d clk_sys: BIOS bytes %0d by the CPU, %0d by DMA, %0d cycles of 6; cartridge bytes %0d; VRAM writes %0d, lines %0d, sound moved %0d", cyc, n_cpu, n_dma, n_fast, n_gb, n_wv, n_hs, n_aud);
	$display("wrong: BIOS %0d, cartridge %0d; region now %s", e_s, e_g, emu.pll.cur ? "NTSC" : "PAL");
	chip.report("emu");
	if (e_s == 0 && e_g == 0 && n_cpu > 2000 && n_dma > 1000 && n_fast > 1000 && n_gb > 1000 && n_wv > 200 && n_hs > 40 && !emu.pll.cur && emu.RESET_N && early <= 1 && chip.n_mode == 1 && chip.n_ref_pre_mrs == 8 && n_aud > 0 &&
	    chip.v_trcd == 0 && chip.v_trp == 0 && chip.v_trp_ref == 0 && chip.v_trc == 0 && chip.v_trfc == 0 && chip.v_trrd == 0 && chip.v_setup == 0 && chip.v_hold == 0 &&
	    chip.v_noact == 0 && chip.v_actopen == 0 && chip.v_refopen == 0 && chip.v_dqclash == 0) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
