// SPDX-License-Identifier: GPL-3.0-or-later
// hps_io for tb/de25/neogeo_sys.sh: the ports neogeo.sv connects, driven by the bench (neogeo_sys_tb.sv, "main side")
module hps_io #(parameter CONF_STR = "", WIDE = 1, VDNUM = 2, BLKSZ = 2)
(
	input             clk_sys,
	inout     [383:0] HPS_BUS,
	inout      [35:0] EXT_BUS,
	output            forced_scandoubler,
	output     [15:0] joystick_0, joystick_1, joystick_2, joystick_3,
	output      [8:0] spinner_0, spinner_1,
	output     [24:0] ps2_mouse,
	output      [1:0] buttons,
	output     [10:0] ps2_key,
	output     [63:0] status,
	input      [15:0] status_menumask,
	output     [64:0] RTC,
	output     [15:0] sdram_sz,
	inout      [21:0] gamma_bus,
	output            ioctl_wr,
	output     [26:0] ioctl_addr,
	output     [15:0] ioctl_dout,
	output            ioctl_download,
	output      [7:0] ioctl_index,
	input             ioctl_wait,
	input      [31:0] sd_lba[2],
	input       [1:0] sd_rd, sd_wr,
	output      [1:0] sd_ack,
	output      [7:0] sd_buff_addr,
	output     [15:0] sd_buff_dout,
	input      [15:0] sd_buff_din[2],
	output            sd_buff_wr,
	output      [1:0] img_mounted,
	output            img_readonly,
	output     [63:0] img_size
);
assign forced_scandoubler = 0;
assign joystick_0 = tb.joy, joystick_1 = 0, joystick_2 = 0, joystick_3 = 0;
assign spinner_0 = 0, spinner_1 = 0, ps2_mouse = 0, ps2_key = 0, buttons = 0;
assign status = tb.status;
assign RTC = 65'h0_0006_2412_2600_0000;
assign sdram_sz = 16'h8003;
assign ioctl_wr = tb.io_wr, ioctl_addr = tb.io_addr, ioctl_dout = tb.io_dout, ioctl_download = tb.io_dl, ioctl_index = tb.io_idx;
assign tb.io_wait = ioctl_wait;
// The save file, 144 blocks of 256 words: made up here, given at the core's sd_rd; what the core saves goes into the trace
reg ack = 0, bwr = 0; reg [7:0] ba = 0; reg [15:0] bd = 0; reg [31:0] h; integer w, nld = 0, nsv = 0;
always begin
	@(posedge clk_sys);
	if (sd_rd[0] | sd_wr[0]) begin
		h = 0; repeat (20) @(posedge clk_sys);
		ack <= 1; repeat (4) @(posedge clk_sys);
		for (w = 0; w < 256; w = w + 1) begin
			ba <= w[7:0]; bd <= {sd_lba[0][7:0], w[7:0]} * 16'd40503 ^ {w[7:0], sd_lba[0][7:0]};
			@(posedge clk_sys); bwr <= tb.sv_load; @(posedge clk_sys); bwr <= 0; repeat (3) @(posedge clk_sys);
			h = {h[30:0], h[31] ^ h[21] ^ h[1] ^ h[0]} ^ {16'd0, sd_buff_din[0]};
		end
		if (tb.sv_load) nld = nld + 1;
		else begin nsv = nsv + 1; $fwrite(tb.ft, "S %0d %h\n", sd_lba[0], h); end
		ack <= 0; repeat (4) @(posedge clk_sys);
	end
end
assign sd_ack = {1'b0, ack}, sd_buff_addr = ba, sd_buff_dout = bd, sd_buff_wr = bwr;
assign img_mounted = {1'b0, tb.sv_mount}, img_readonly = 0, img_size = 64'h12000;
assign gamma_bus[20:0] = {clk_sys, 20'd0};
assign EXT_BUS[35:33] = 0, EXT_BUS[31:16] = 0;
endmodule
