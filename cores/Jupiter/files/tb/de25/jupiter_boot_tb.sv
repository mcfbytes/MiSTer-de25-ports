// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/jupiter_boot.sh: the whole emu with its own ROM and a stub hps_io. The host's side moves 1 ns after a falling
// edge and the hash reads on the falling edge, so neither races with a register; ce_* also move there and are not hashed.
`timescale 1ps/1ps
module tb;
reg CLK_50M = 0;
always #9615 CLK_50M = ~CLK_50M;            // the PLL stand-ins pass this on as clk_sys, 52 MHz
reg         RESET = 1;
reg  [31:0] status = 0;
reg  [10:0] ps2_key = 0;
reg         dl = 0, wr = 0;
reg  [26:0] ad = 0;
reg   [7:0] dt = 0;

wire        CLK_VIDEO, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE, LED_USER;
wire  [7:0] VGA_R, VGA_G, VGA_B;
wire [15:0] AUDIO_L;
emu emu(.CLK_50M(CLK_50M), .RESET(RESET), .CLK_VIDEO(CLK_VIDEO), .CE_PIXEL(CE_PIXEL), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
	.VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_DE(VGA_DE), .AUDIO_L(AUDIO_L), .LED_USER(LED_USER), .HDMI_WIDTH(12'd1920),
	.HDMI_HEIGHT(12'd1080), .SD_MISO(1'b1), .SD_CD(1'b1), .CLK_AUDIO(1'b0), .DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .USER_IN(7'h7f), .OSD_STATUS(1'b0));

wire clk = emu.clk_sys;
wire ioctl_wait = emu.ioctl_wait;

function [7:0] xram(input [13:0] a);
`ifdef MISTER_DE25
	xram = emu.ace.xram.g_ram.ram.mem[a];
`else
	xram = emu.ace.xram.altsyncram_component.mem[a];
`endif
endfunction
function [7:0] sram(input [9:0] a);
`ifdef MISTER_DE25
	sram = emu.ace.sram.g_ram.ram.mem[a];
`else
	sram = emu.ace.sram.altsyncram_component.mem[a];
`endif
endfunction

// ---- a hash of the machine's buses, picture and sound, printed every 2^20 clocks; +from and +to print single clocks
wire [255:0] obs = {emu.ace.cpu_addr, emu.ace.cpu_dout, emu.ace.sram_dout, emu.ace.uram_dout, emu.ace.xram_dout, emu.ace.eram_dout,
	emu.ace.rom_dout, emu.ace.io_dout, emu.ace.mreq_n, emu.ace.iorq_n, emu.ace.rd_n, emu.ace.wr_n,
	emu.video_out, emu.hsync, emu.vsync, emu.hblank, emu.vblank, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_DE, CE_PIXEL,
	AUDIO_L, ioctl_wait, LED_USER, emu.loader_addr, emu.loader_data, emu.loader_wr, emu.loader_en};
reg [63:0] h = 64'hCBF29CE484222325;
reg        run = 0;
integer    n = 0, from = -1, to = -1, k, f;
integer    beeps = 0, pixels = 0;
reg        spk = 0;
reg [8*200:1] name;
initial begin
	if(!$value$plusargs("trace=%s", name)) name = "trace";
	void'($value$plusargs("from=%d", from));
	void'($value$plusargs("to=%d", to));
	f = $fopen(name, "w");
end
always @(negedge clk) if(run) begin
	for(k = 0; k < 4; k = k + 1) h = (h ^ obs[64*k +: 64]) * 64'h00000100000001B3;
	if(emu.spk != spk) beeps = beeps + 1;
	spk = emu.spk;
	if(CE_PIXEL && VGA_DE && VGA_R != 0) pixels = pixels + 1;
	if(n >= from && n < to) $fwrite(f, "%0d %h\n", n, obs);
	n = n + 1;
	if(n[19:0] == 0) $fwrite(f, "H %0d %h\n", n, h);
end

// ---- the host
task tick(input integer clocks);
	begin
		repeat(clocks) @(negedge clk);
		#1000;
	end
endtask

localparam FRAME = 416*312*8;
task key(input [7:0] code);
	begin
		ps2_key = {~ps2_key[10], 1'b1, 1'b0, code}; tick(4*FRAME);
		ps2_key = {~ps2_key[10], 1'b0, 1'b0, code}; tick(4*FRAME);
	end
endtask

integer fd, c, i, bad, lit;
integer fails = 0;
task load(input [8*200:1] file);
	begin
		fd = $fopen(file, "rb");
		if(fd == 0) begin $display("FAIL no file %0s", file); $finish; end
		dl = 1; ad = 0; tick(4);
		c = $fgetc(fd);
		while(c >= 0) begin
			while(ioctl_wait) tick(1);
			dt = c[7:0]; wr = 1; tick(1); wr = 0; tick(15);
			ad = ad + 1;
			c = $fgetc(fd);
		end
		while(ioctl_wait) tick(1);
		tick(200);
		dl = 0;
		$fclose(fd);
	end
endtask

reg [7:0] want[0:23];
task snapshot(input [8*200:1] file, input [8*200:1] hex);
	begin
		load(file);
		$readmemh(hex, want);
		tick(FRAME);                       // the CPU starts at the next vsync
		beeps = 0;
		tick(2*FRAME);
		bad = 0;
		for(i = 0; i < 24; i = i + 1) if(xram(14'h082A + i[13:0]) != want[i]) begin
			bad = bad + 1;
			$display("  %h: %h, wanted %h", 16'h482A + i[15:0], xram(14'h082A + i[13:0]), want[i]);
		end
		lit = 0;
		for(i = 0; i < 768; i = i + 1) if(sram(i[9:0]) == 8'h2A) lit = lit + 1;
		// 4842 holds the keyboard port with no key down
		if(bad != 0 || lit != 768 || beeps < 100 || xram(14'h0842) != 8'hDF) begin
			fails = fails + 1;
			$display("FAIL snapshot %0s: %0d wrong bytes, %0d stars, %0d beeps, keyboard %h", file, bad, lit, beeps, xram(14'h0842));
		end
		else $display("ok   snapshot %0s: every register, 768 stars, %0d beeps", file, beeps);
	end
endtask

// c.ace: the flags after 256 OUTI (from 4CFE down) and 256 INI (from 4EFE down) as the Z80's documents give them
reg [7:0] wantf[0:511];
integer at;
task block(input [8*200:1] file, input [8*200:1] hex);
	begin
		load(file);
		$readmemh(hex, wantf);
		tick(3*FRAME);
		bad = 0;
		for(i = 0; i < 512; i = i + 1) begin
			at = (i < 256 ? 16'h0CFE : 16'h0EFE) - 2*(i % 256);
			if(xram(at[13:0]) != wantf[i]) begin
				bad = bad + 1;
				if(bad <= 8) $display("  flags %0d: %h, wanted %h", i, xram(at[13:0]), wantf[i]);
			end
		end
		if(bad != 0 || xram(14'h0842) != 8'h5A) begin
			fails = fails + 1;
			$display("FAIL block in and out: %0d of 512 flags wrong, end mark %h", bad, xram(14'h0842));
		end
		else $display("ok   block in and out: 512 flags");
	end
endtask

task screen;
	begin
		lit = 0;
		for(i = 0; i < 768; i = i + 1) begin
			c = 0;
			c[6:0] = sram(i[9:0]);
			if(c > 32) lit = lit + 1;
			$write("%c", (c >= 32 && c < 127) ? c[7:0] : 8'h2E);
			if(i % 32 == 31) $write("|\n");
		end
	end
endtask

reg [8*200:1] fa, ha, fb, hb, fc, hc;
initial begin
	if(!$value$plusargs("a=%s", fa) || !$value$plusargs("ha=%s", ha) || !$value$plusargs("b=%s", fb) || !$value$plusargs("hb=%s", hb)
		|| !$value$plusargs("c=%s", fc) || !$value$plusargs("hc=%s", hc)) begin
		$display("FAIL needs +a +ha +b +hb +c +hc"); $finish;
	end
	tick(4000);
	RESET = 0;
	tick(10);
	run = 1;
	if(!$test$plusargs("nokeys")) begin
		tick(12*FRAME);                    // the ROM starts
		key(8'h2A); key(8'h4B); key(8'h43); key(8'h1B); key(8'h2C); key(8'h5A);   // VLIST and ENTER
		tick(40*FRAME);
		screen;
		if(lit < 200) begin fails = fails + 1; $display("FAIL VLIST: %0d characters", lit); end
		else $display("ok   VLIST: %0d characters", lit);
	end
	snapshot(fa, ha);
	snapshot(fb, hb);                      // a second file over the first, with an SP that ace.sv must repair
	block(fc, hc);
	status = 32'h1; tick(1000); status = 32'h20; tick(12*FRAME);                  // an OSD reset, then CPU speed x4
	snapshot(fa, ha);
	if(pixels < 100000) begin fails = fails + 1; $display("FAIL the picture: %0d lit pixels", pixels); end
	$display("END %0d clocks, %0d lit pixels, %0d failures", n, pixels, fails);
	$fwrite(f, "H %0d %h end\n", n, h);
	$fclose(f);
	$finish;
end
endmodule

// what emu needs of hps_io: the bench's status word, keys and download
module hps_io #(parameter CONF_STR = "") (
	input wire clk_sys,
`ifdef MISTER_LW
	inout wire [383:0] HPS_BUS,
`else
	inout wire [45:0] HPS_BUS,
`endif
	output wire [31:0] joystick_0, output wire [31:0] joystick_1, output wire [10:0] ps2_key, output wire [1:0] buttons,
	output wire forced_scandoubler, output wire [127:0] status, output wire ioctl_download, output wire [15:0] ioctl_index,
	output wire ioctl_wr, output wire [26:0] ioctl_addr, output wire [7:0] ioctl_dout, input wire ioctl_wait);
assign {joystick_0, joystick_1, buttons, forced_scandoubler} = 0;
assign status         = {96'd0, tb.status};
assign ps2_key        = tb.ps2_key;
assign ioctl_download = tb.dl;
assign ioctl_index    = 16'd1;
assign ioctl_wr       = tb.wr;
assign ioctl_addr     = tb.ad;
assign ioctl_dout     = tb.dt;
endmodule

// the PLLs pass the reference on; both builds count the same clk_sys edges from the first one
`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk & ~rst;
assign locked   = ~rst;
endmodule
`else
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked   = 1'b1;
endmodule
`endif
