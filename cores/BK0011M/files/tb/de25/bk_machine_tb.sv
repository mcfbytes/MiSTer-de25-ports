// SPDX-License-Identifier: GPL-3.0-or-later
// One BK (emu) for tb/de25/bk_machine.sh, which builds it from upstream's text and from the DE25 text and compares the two
// outputs: hashes of the CPU's bus and of picture and sound every 2^16 clocks from the end of the reset on. Not a timing check of the SDRAM: that is
// sdram_v21.sh's. The framework's parts are stubs, and the reset comes from here, two clocks early on the DE25 side.
`timescale 1ps/1ps
module bk_machine_tb;
integer N; reg [31:0] st; reg [8*200-1:0] hex;
wire        ck, cas, ras, we_n, dml, dmh; wire [12:0] a; wire [1:0] ba; wire [15:0] dq;
emu emu(.CLK_50M(ck), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .SDRAM_CLK(), .SDRAM_CKE(), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQ(dq),
	.SDRAM_DQML(dml), .SDRAM_DQMH(dmh), .SDRAM_nCS(), .SDRAM_nCAS(cas), .SDRAM_nRAS(ras), .SDRAM_nWE(we_n));

// 96 and 48 MHz with edges in common, taken by the pll stub below
reg clk = 0, clk48 = 0;
always begin #5208 clk = 1; clk48 = ~clk48; #5208 clk = 0; end
assign ck = clk;

// the chip: bank 0 alone is used, 1 M words of it. Commands are taken on the falling edge, half a clock after they leave.
reg  [15:0] mem [0:(1<<20)-1];
reg  [12:0] row; reg [15:0] q1, q2, q3; reg v1 = 0, v2 = 0, v3 = 0;
wire [19:0] at = {a[6:0], row};             // the controller's row is addr[13:1], its column addr[22:14]
integer reads = 0, writes = 0;
always @(negedge clk) begin
	v1 <= 0; v2 <= v1; q2 <= q1; v3 <= v2; q3 <= q2;
	case ({ras, cas, we_n})
		3'b011: row <= a;
		3'b101: begin q1 <= mem[at]; v1 <= 1; reads <= reads + 1; end
		3'b100: begin
			if (!dml) mem[at][7:0] <= dq[7:0];
			if (!dmh) mem[at][15:8] <= dq[15:8];
			writes <= writes + 1;
		end
		default: ;
	endcase
end
// READ leaves at edge n and is taken at n+0.5: on the pins from n+2.5 to n+3.5, over the controller's edge n+3
assign dq = v3 ? q3 : 16'hZZZZ;

// the reset: [0] goes to the DE25 text, whose synchroniser adds two clocks, [1] and one more flop to upstream's
reg [1:0] dclo_e = 2'b11, aclo_e = 2'b11;
integer t = 0, strobes = 0, opcodes = 0, keys = 0;
reg        seen [0:65535];                  // the opcodes the CPU has had in its instruction register
reg [31:0] lf = 32'h1ACE5EED;
reg [63:0] h = 64'hCBF29CE484222325;
reg [63:0] v = 64'hCBF29CE484222325;         // picture and sound, at every clock
reg        old = 0;
wire [47:0] bus = {emu.bus_addr, emu.cpu_dout, emu.bus_sync, emu.bus_we, emu.bus_wtbt, emu.cpu_ack, emu.cpu_din_out, emu.cpu_dout_out,
	emu.cpu_dout_in, emu.cpu_virq, emu.cpu_iacko, emu.bus_reset, emu.cpu_psel, emu.irq2, emu.fdd_step, emu.fdd_write};
initial begin
	if (!$value$plusargs("N=%d", N)) N = 1000000;
	if (!$value$plusargs("STATUS=%h", st)) st = 0;
end
`ifdef BK_RESET
// The start: BK0011M.sv's own reset. The host pulses status[0] or does not; a download holds the start off.
reg dl = 0; integer bad = 0, s0, starts = 0; reg od = 1, cold = 0;
always @(posedge clk) begin
	t <= t + 1; od <= emu.cpu_dclo; if (t > 100 && od & ~emu.cpu_dclo) begin starts <= starts + 1; cold <= emu.cold_start; end
	old <= emu.bus_stb; if (emu.bus_stb & ~old) strobes <= strobes + 1;
end
task check(input ok, input [8*60-1:0] what); begin $display("%0s %0s (%0d starts, %0d strobes)", ok ? "ok  " : "BAD ", what, starts, strobes); if (!ok) bad = bad + 1; end endtask
task clocks(input integer n); begin repeat (n) @(negedge clk); end endtask
initial begin
	if (!$value$plusargs("STATUS=%h", st)) st = 0;
	clocks(100000); dl = 1; clocks(300000); dl = 0;
	check(!emu.sys_ready && starts == 0, "a download and nothing yet: in reset");
	clocks(191000); check(!emu.sys_ready && starts == 0, "just before the limit: in reset");
	clocks(400000); check(emu.sys_ready && starts == 1 && cold, "no pulse: started after the limit, cold"); check(strobes > 200, "and the CPU runs");
	st[0] = 1; clocks(20000); check(!emu.sys_ready && emu.cpu_dclo && starts == 1, "a late pulse: back in reset");
	st[0] = 0; clocks(20); check(emu.sys_ready, "its end: ready"); clocks(20000);
	check(starts == 2 && cold, "started again, cold"); check(!emu.cold_req, "the request for it is gone");
	s0 = strobes; clocks(400000); check(strobes > s0 + 200 && starts == 2, "and the CPU runs on");
	st[0] = 1; clocks(20000); check(emu.sys_ready && !emu.cpu_dclo, "a later pulse is no reset, as upstream"); st[0] = 0; clocks(20000);
	check(starts == 2 && emu.sys_ready, "nor is its end");
	st[2] = 1; clocks(2000); check(emu.cpu_dclo, "the menu's reset"); st[2] = 0; clocks(20000); check(starts == 3 && !cold, "started again, warm");
	if (bad == 0) $display("PASS bk_machine start"); else $display("FAIL bk_machine start: %0d", bad);
	$finish;
end
`else
wire dl = 0;
always @(posedge clk) begin
	t <= t + 1;
	if (t == 40000) dclo_e[0] <= 0;
	if (t == 60000) aclo_e[0] <= 0;
	dclo_e[1] <= dclo_e[0]; aclo_e[1] <= aclo_e[0];
	if (t > 40010) begin
		h <= (h ^ {16'd0, bus}) * 64'h100000001B3;
		v <= (v ^ {emu.VGA_R, emu.VGA_G, emu.VGA_B, emu.VGA_HS, emu.VGA_VS, emu.VGA_DE, emu.CE_PIXEL, emu.AUDIO_L[15:6], emu.AUDIO_R[15:6], 4'd0} ) * 64'h100000001B3;
		if (!seen[emu.cpu.core.ir]) begin seen[emu.cpu.core.ir] <= 1; opcodes <= opcodes + 1; end
		old <= emu.bus_stb;
		if (emu.bus_stb & ~old) strobes <= strobes + 1;
		if (t[15:0] == 0) $display("%0d %h bus %h video %h", t, h, bus, v);
	end
	if (t[15:0] == 16'h8000) begin              // a key goes down or up, or the mouse moves, each 0.7 ms
		lf <= {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]} ^ {31'd0, t[17]}; keys <= keys + 1;
	end
	if (t == 40000 + N) begin 
		$display("END %0d strobes %0d reads %0d opcodes %0d keys %0d loops %0d traps %0d %0d %0d %0d %0d %0d %0d irqs %0d %0d %0d hash %h %h", t, strobes, reads, opcodes, keys,
			mem[20'h30E], mem[20'h300], mem[20'h301], mem[20'h302], mem[20'h303], mem[20'h304], mem[20'h305], mem[20'h306], mem[20'h307], mem[20'h308], mem[20'h309], h, v);
		$finish; end
end
`endif
endmodule

module pll(input refclk, rst, output outclk_0, outclk_1, outclk_2, output locked);
assign outclk_0 = refclk; assign outclk_1 = bk_machine_tb.clk48; assign outclk_2 = ~refclk; assign locked = bk_machine_tb.t > 20;
endmodule

`ifndef BK_RESET
module vm1_reset(input clk, reset, output dclo, aclo);
`ifdef MISTER_DE25
// the two flops in BK0011M.sv follow: cpu_dclo and cpu_aclo change on the same clock as in the other build
assign dclo = bk_machine_tb.dclo_e[0]; assign aclo = bk_machine_tb.aclo_e[0];
`else
reg d = 1, a = 1;
always @(posedge clk) begin d <= bk_machine_tb.dclo_e[1]; a <= bk_machine_tb.aclo_e[1]; end
assign dclo = d; assign aclo = a;
`endif
endmodule

`endif
module hps_io #(parameter CONF_STR = "", WIDE = 0, VDNUM = 1)
(
	input clk_sys, inout [45:0] HPS_BUS, output [10:0] ps2_key, input [2:0] ps2_kbd_led_use, ps2_kbd_led_status, output [24:0] ps2_mouse,
	output [31:0] joystick_0, joystick_1, output [1:0] buttons, output forced_scandoubler, output [31:0] status, input [15:0] status_menumask,
	inout [21:0] gamma_bus, input [31:0] sd_lba[VDNUM], input [VDNUM-1:0] sd_rd, sd_wr, output [VDNUM-1:0] sd_ack, output [12:0] sd_buff_addr,
	output [15:0] sd_buff_dout, input [15:0] sd_buff_din[VDNUM], output sd_buff_wr, output [VDNUM-1:0] img_mounted, output img_readonly,
	output [63:0] img_size, output ioctl_download, ioctl_wr, output [26:0] ioctl_addr, output [15:0] ioctl_dout, ioctl_index
);
// scan codes, buttons and movements from the bench's random register
wire [31:0] lf = bk_machine_tb.lf; wire [1:0] n = bk_machine_tb.keys[1:0];
assign ps2_key = {n[1], ~n[1] ^ lf[9], lf[8] & lf[10], lf[7:0]}; assign ps2_mouse = {n[0] & ~n[1], lf[23:0]};
assign joystick_0 = lf[31] ? {28'd0, lf[14:11]} : 32'd0;
assign {joystick_1, buttons, forced_scandoubler, sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr, img_mounted,
	img_readonly, img_size, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index} = '0;
assign ioctl_download = bk_machine_tb.dl;
assign status = bk_machine_tb.st;
endmodule

module video_freak(input CLK_VIDEO, CE_PIXEL, VGA_VS, input [11:0] HDMI_WIDTH, HDMI_HEIGHT, output VGA_DE, output [12:0] VIDEO_ARX, VIDEO_ARY,
	input VGA_DE_IN, input [11:0] ARX, ARY, CROP_SIZE, input [4:0] CROP_OFF, input [2:0] SCALE);
assign {VGA_DE, VIDEO_ARX, VIDEO_ARY} = '0;
endmodule

module video_mixer #(parameter LINE_LENGTH = 0, HALF_DEPTH = 0, GAMMA = 0)
	(input CLK_VIDEO, output CE_PIXEL, input ce_pix, scandoubler, hq2x, inout [21:0] gamma_bus, input [3:0] R, G, B, input HSync, VSync, HBlank, VBlank,
	input HDMI_FREEZE, output freeze_sync, output [7:0] VGA_R, VGA_G, VGA_B, output VGA_VS, VGA_HS, VGA_DE);
assign CE_PIXEL = ce_pix; assign {freeze_sync, VGA_R, VGA_G, VGA_B, VGA_VS, VGA_HS, VGA_DE} = {1'b0, R, R, G, G, B, B, VSync, HSync, ~HBlank & ~VBlank};
endmodule

module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "",
	power_up_high = "", width = 1) (input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = ~outclock;
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

// the ROM's two forms: upstream's altsyncram and ram_a5.sv's one-port altera_syncram, both from the .mif in hex
module bk_rom(input clock, wren, input [15:0] address, data, output reg [15:0] q);
reg [15:0] mem [0:65535]; reg [8*200-1:0] f;
initial if ($value$plusargs("HEX=%s", f)) $readmemh(f, mem); else begin $display("no +HEX"); $finish; end
always @(posedge clock) begin if (wren) mem[address] <= data; q <= mem[address]; end
endmodule
`ifdef MISTER_DE25
module altera_syncram #(parameter operation_mode = "", width_a = 16, widthad_a = 16, numwords_a = 65536, outdata_reg_a = "", outdata_aclr_a = "",
	clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "", power_up_uninitialized = "", ram_block_type = "",
	intended_device_family = "", lpm_type = "", init_file = "")
	(input clock0, wren_a, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, output [width_a-1:0] q_a);
bk_rom rom(.clock(clock0), .wren(wren_a), .address(address_a), .data(data_a), .q(q_a));
endmodule
`else
module altsyncram #(parameter address_aclr_b = "", address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	init_file = "", intended_device_family = "", lpm_type = "", numwords_a = 0, numwords_b = 0, operation_mode = "", outdata_aclr_b = "", outdata_reg_b = "",
	power_up_uninitialized = "", read_during_write_mode_mixed_ports = "", widthad_a = 16, widthad_b = 16, width_a = 16, width_b = 16, width_byteena_a = 1)
	(input [15:0] address_a, address_b, data_a, data_b, input clock0, clock1, wren_a, wren_b, aclr0, aclr1, addressstall_a, addressstall_b, byteena_a,
	byteena_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b, output [15:0] q_a, q_b, output [2:0] eccstatus);
bk_rom rom(.clock(clock0), .wren(wren_a), .address(address_a), .data(data_a), .q(q_b));
endmodule
`endif
