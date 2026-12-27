// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/coco_lock.sh: one of the two machines. `emu` whole, with stand-ins for hps_io, the PLL and the ADC that take
// their values from this module's ports; with UP also stand-ins for upstream's Cyclone V parts and the SDRAM chip.
`timescale 1ns/1ps
module coco_side(
	input clk, clk50, rst,
	input [31:0] status, input [1:0] buttons, input [10:0] ps2_key, input [31:0] joy1, joy2, input [15:0] joya1, joya2,
	input dl, dl_wr, input [15:0] dl_index, input [26:0] dl_addr, input [7:0] dl_data,
	input [4:0] mounted, input ro, input [63:0] size, input [4:0] ack, input [13:0] ba, input [7:0] bd, input bw,
	input gwr, input [9:0] gaddr, input [7:0] gval, input gen, input [11:0] adc, input adc_sync,
	output [31:0] cpu, output [7:0] din, output [11:0] ctl, output [28:0] pix, output [31:0] vga, output [33:0] snd,
	output [4:0] rd, wr, output [31:0] lba[5], output [7:0] bq[5], output [29:0] tape, output [25:0] ff40, output [23:0] pia, output [31:0] cass, output [3:0] ask, output [7:0] tbyte);

wire rst_sys;
`ifdef UP
// the port passes RESET through this module; here upstream's text gets the same, so that both start in one clock
de25_rst_sync hold(.clk(clk), .src(rst), .q(rst_sys));
`else
assign rst_sys = rst;
`endif
wire [7:0] VGA_R, VGA_G, VGA_B; wire VGA_HS, VGA_VS, VGA_DE, CE_PIXEL; wire [1:0] VGA_SL; wire [15:0] AUDIO_L, AUDIO_R;
emu emu(.CLK_50M(clk50), .RESET(rst_sys), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
	.VGA_DE(VGA_DE), .VGA_SL(VGA_SL), .CE_PIXEL(CE_PIXEL), .AUDIO_L(AUDIO_L), .AUDIO_R(AUDIO_R), .OSD_STATUS(1'b0));

assign cpu = {emu.dragoncoco.clk_E, emu.dragoncoco.clk_Q, emu.dragoncoco.cpu_rw, 5'd0, emu.dragoncoco.cpu_dout, emu.dragoncoco.cpu_addr};
assign din = emu.dragoncoco.dragon64 ? emu.dragoncoco.cpu_din64 : emu.dragoncoco.cpu_din;
assign ctl = {emu.dragoncoco.reset_n, emu.dragoncoco.halt, emu.dragoncoco.nmi, emu.dragoncoco.irq, emu.dragoncoco.firq, emu.dragoncoco.cart_loaded,
	emu.dragoncoco.disk_cart_enabled, emu.cas_relay, emu.roms_found};
assign pix = {emu.HSync, emu.VSync, emu.HBlank, emu.VBlank, emu.vclk, emu.rr, emu.gg, emu.bb};
assign vga = {1'b0, CE_PIXEL, VGA_SL, VGA_HS, VGA_VS, VGA_DE, 1'b0, VGA_R, VGA_G, VGA_B};
assign snd = {emu.casdout, emu.dragoncoco.casdout, AUDIO_L, AUDIO_R};
assign rd = emu.sd_rd; assign wr = emu.sd_wr;
assign tape = {emu.cas_relay, emu.sdram_rd, emu.load_tape, 2'd0, emu.sdram_addr};
genvar g; generate for (g = 0; g < 5; g = g + 1) begin : sd assign lba[g] = emu.sd_lba[g]; assign bq[g] = emu.sd_buff_din[g]; end endgenerate
assign pia = {emu.dragoncoco.kb_cols, emu.dragoncoco.kb_rows, emu.dragoncoco.hilo, emu.dragoncoco.fs_n, emu.dragoncoco.hs_n, emu.dragoncoco.sela, emu.dragoncoco.selb, emu.dragoncoco.snden, 2'd0};
`define CW emu.dragoncoco.CoCo3_Cassette_Write
assign cass = {`CW.byte_clk, `CW.look_for_sync, `CW.sd_hold, `CW.wave_negative, 1'b0, `CW.p_state, 1'b0, `CW.bit_count, `CW.st_state, `CW.incomming_reg};
// a controller in the state that raises its request (STATE_WAIT_READ_1, STATE_WAIT_WRITE_1)
`define ASK(n) (emu.dragoncoco.coco_fdc.coco_wd1793_``n.state == 4 || emu.dragoncoco.coco_fdc.coco_wd1793_``n.state == 11)
assign ask = {`ASK(3), `ASK(2), `ASK(1), `ASK(0)};
assign tbyte = emu.sdram_data[7:0];
assign ff40 = {emu.dragoncoco.coco_fdc.drive_index, emu.dragoncoco.coco_fdc.HALT_EN, emu.dragoncoco.coco_fdc.MOTOR, emu.dragoncoco.coco_fdc.WRT_PREC,
	emu.dragoncoco.coco_fdc.DENSITY, emu.dragoncoco.coco_fdc.DRIVE_SEL_EXT, emu.dragoncoco.WR_CK_ENA, emu.dragoncoco.ff40_write, 9'd0};
endmodule

module pll(input refclk, input rst, output outclk_0, output locked);
assign outclk_0 = coco_side.clk; assign locked = ~coco_side.rst;
endmodule

module ltc2308 #(parameter NUM_CH = 2, ADC_RATE = 96000, CLK_RATE = 50000000)
	(input reset, input clk, inout [3:0] ADC_BUS, output reg dout_sync, output reg [NUM_CH*12-1:0] dout);
always @(posedge clk) begin dout_sync <= coco_side.adc_sync; dout <= coco_side.adc; end
endmodule

// hps_io's ports that CoCo2.sv connects, straight from the bench
module hps_io #(parameter CONF_STR = "", VDNUM = 1, BLKSZ = 2)
	(input clk_sys, inout [`ifdef UP 48 `else 383 `endif :0] HPS_BUS, inout [35:0] EXT_BUS, input ioctl_wait, inout [21:0] gamma_bus, output forced_scandoubler,
	output [1:0] buttons, output [127:0] status, input [15:0] status_menumask, output ioctl_download, ioctl_wr, output [26:0] ioctl_addr,
	output [7:0] ioctl_dout, output [15:0] ioctl_index, output [4:0] img_mounted, output img_readonly, output [63:0] img_size,
	input [31:0] sd_lba[VDNUM], input [5:0] sd_blk_cnt[VDNUM], input [4:0] sd_rd, sd_wr, output [4:0] sd_ack, output [13:0] sd_buff_addr,
	output [7:0] sd_buff_dout, input [7:0] sd_buff_din[VDNUM], output sd_buff_wr, output [31:0] joystick_0, joystick_1,
	output [15:0] joystick_l_analog_0, joystick_l_analog_1, output [10:0] ps2_key);
assign gamma_bus[20:0] = {clk_sys, coco_side.gen, coco_side.gwr, coco_side.gaddr, coco_side.gval};
assign {forced_scandoubler, buttons, status} = {1'b0, coco_side.buttons, 96'd0, coco_side.status};
assign {ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index} = {coco_side.dl, coco_side.dl_wr, coco_side.dl_addr, coco_side.dl_data, coco_side.dl_index};
assign {img_mounted, img_readonly, img_size} = {coco_side.mounted, coco_side.ro, coco_side.size};
assign {sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr} = {coco_side.ack, coco_side.ba, coco_side.bd, coco_side.bw};
assign {joystick_0, joystick_1, joystick_l_analog_0, joystick_l_analog_1, ps2_key} = {coco_side.joy1, coco_side.joy2, coco_side.joya1, coco_side.joya2, coco_side.ps2_key};
endmodule

`ifdef UP
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "",
	power_up_high = "", width = 1) (input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
// upstream's dpram.vhd and rtl/dpram_1r1w.vhd as their altsyncram settings read; an open enable is 1
module dpram #(parameter addr_width_g = 8, data_width_g = 8) (input clock_a, clock_b, input [addr_width_g-1:0] address_a, address_b,
	input [data_width_g-1:0] data_a, data_b, input wren_a, wren_b, enable_a, enable_b, output reg [data_width_g-1:0] q_a, q_b);
reg [data_width_g-1:0] mem[0:2**addr_width_g-1];
initial begin q_a = 0; q_b = 0; for (int i = 0; i < 2**addr_width_g; i++) mem[i] = 0; end
always @(posedge clock_a) if (enable_a) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; end
always @(posedge clock_b) begin if (wren_b) mem[address_b] <= data_b; q_b <= wren_b ? data_b : mem[address_b]; end
endmodule
module dpram_1r1w #(parameter numwords_a = 1, widthad_a = 1, width_a = 8) (input [width_a-1:0] data, input [widthad_a-1:0] rdaddress, wraddress,
	input rdclock, wrclock, wren, output reg [width_a-1:0] q);
reg [width_a-1:0] mem[0:2**widthad_a-1];
initial begin q = 0; for (int i = 0; i < 2**widthad_a; i++) mem[i] = 0; end
always @(posedge wrclock) if (wren) mem[wraddress] <= data;
always @(posedge rdclock) q <= mem[rdaddress];
endmodule
// the chip of rtl/sdram.sv, inside its bench copy: CAS latency 2 and the pins' round trip
// (the controller takes the word half a clock after the edge that ends it at the chip), commands taken at SDRAM_CLK's rise, 8192 x 512 words of bank 0
module coco_sdram_chip(input clk, input [2:0] cmd, input [1:0] ba, input [12:0] a, input [1:0] dqm, input [15:0] d, input doe, output reg [15:0] q);
reg [15:0] mem[0:32767]; reg [12:0] row = 0; reg [15:0] q1, q2;
initial begin q = 0; q1 = 0; q2 = 0; for (int i = 0; i < 32768; i++) mem[i] = 0; end
always @(posedge clk) begin
	q <= q2; q2 <= q1; q1 <= 16'hDEAD;
	if (cmd == 3'b011) row <= a;
	if (cmd == 3'b101) q1 <= map(ba, row, a[8:0]) < 32768 ? mem[map(ba, row, a[8:0])] : 16'd0;
	if (cmd == 3'b100 && doe) begin
		if (!dqm[0]) mem[map(ba, row, a[8:0])][7:0] <= d[7:0];
		if (!dqm[1]) mem[map(ba, row, a[8:0])][15:8] <= d[15:8];
	end
end
// sdram.sv's own order: row = address 13:1, column = address 22:14, bank = address 24:23
function automatic [23:0] map(input [1:0] b, input [12:0] r, input [8:0] c); map = {b, c, r}; endfunction
endmodule
`endif
