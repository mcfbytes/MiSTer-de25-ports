// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/zx81_boot.sh: the whole emu with its own ROM and a stub hps_io. The host's side moves 1 ns after a falling
// edge and the hash reads on the falling edge, so neither races with a register; ce_* also move there and are not hashed.
`timescale 1ps/1ps
module tb;
reg CLK_50M = 0;
always #9615 CLK_50M = ~CLK_50M;            // the PLL stand-ins pass this on as clk_sys, 52 MHz
// CHROMA81 on, 8 KB low RAM on, stereo mix 100 %, 16 KB, ZX81
reg  [31:0] status = 32'h0011000C;
reg  [10:0] ps2_key = 0;
reg         dl = 0, wr = 0;
reg   [7:0] ix = 0;
reg  [26:0] ad = 0;
reg   [7:0] dt = 0;

wire        CLK_VIDEO, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE, LED_USER;
wire  [7:0] VGA_R, VGA_G, VGA_B;
wire [15:0] AUDIO_L, AUDIO_R;
emu emu(.CLK_50M(CLK_50M), .RESET(1'b0), .CLK_VIDEO(CLK_VIDEO), .CE_PIXEL(CE_PIXEL), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
	.VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_DE(VGA_DE), .AUDIO_L(AUDIO_L), .AUDIO_R(AUDIO_R), .LED_USER(LED_USER),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .SD_MISO(1'b1), .SD_CD(1'b1), .CLK_AUDIO(1'b0), .DDRAM_BUSY(1'b0),
	.DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .USER_IN(7'h7f), .OSD_STATUS(1'b0));

wire clk = emu.clk_sys;

function [7:0] ram(input [15:0] a);         // the machine's address; 16 KB from 4000
`ifdef MISTER_DE25
	ram = emu.ram.g_ram.ram.mem[a];
`else
	ram = emu.ram.altsyncram_component.mem[a];
`endif
endfunction

// ---- a hash of the machine's buses, picture and sound, printed every 2^20 clocks; +from and +to print single clocks
// past the load patch's 7 bytes upstream reads outside an array: the CPU never takes that byte, so it is left out
wire [15:0] pi   = emu.addr - (emu.zx81 ? 16'h0347 : 16'h0207);
wire        past = emu.tapeloader && (pi > 6);
wire [255:0] obs = {emu.addr, emu.cpu_dout, past ? 16'd0 : {emu.cpu_din, emu.mem_out}, emu.ram_a, emu.ram_out, emu.rom_out, emu.ch81_out,
	emu.qs_out, emu.psg_out, emu.io_dout, emu.nMREQ, emu.nIORQ, emu.nRD, emu.nWR, emu.nM1, emu.nRFSH, emu.nHALT, emu.nNMI, emu.nWAIT,
	emu.video_out, emu.hsync, emu.vsync, emu.hblank, emu.vblank, emu.slow_mode, emu.reset, emu.ch81_dat, emu.tape_addr, emu.tapeloader,
	emu.tapewrite_we, emu.row_counter, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_DE, CE_PIXEL, LED_USER, AUDIO_L, AUDIO_R};
reg [63:0] h = 64'hCBF29CE484222325;
integer    n = 0, from = -1, to = -1, k, f;
integer    lines = 0;
reg        hs = 0;
reg [8*200:1] name;
initial begin
	if(!$value$plusargs("trace=%s", name)) name = "trace";
	void'($value$plusargs("from=%d", from));
	void'($value$plusargs("to=%d", to));
	f = $fopen(name, "w");
end
always @(negedge clk) begin
	for(k = 0; k < 4; k = k + 1) h = (h ^ obs[64*k +: 64]) * 64'h00000100000001B3;
	if(VGA_HS && !hs) lines = lines + 1;
	hs = VGA_HS;
	if(n >= from && n < to) $fwrite(f, "%0d %h\n", n, obs);
	n = n + 1;
	if(n[19:0] == 0) $fwrite(f, "H %0d %h\n", n, h);
end

// ---- the host. A delay and not a count of edges, which Verilator runs faster
task tick(input integer clocks);
	begin
		#(clocks * 64'd19230);             // whole clocks: the host stays 1 ns after a falling edge
	end
endtask

localparam FRAME = 207*310*16;
task key(input [7:0] code);
	begin
		ps2_key = {~ps2_key[10], 1'b1, 1'b0, code}; tick(5*FRAME);
		ps2_key = {~ps2_key[10], 1'b0, 1'b0, code}; tick(5*FRAME);
	end
endtask

integer fd, c, i, bad, b0, size;
integer fails = 0;
reg [7:0] file[0:16383];
task load(input [8*200:1] path, input [7:0] index);
	begin
		fd = $fopen(path, "rb");
		if(fd == 0) begin $display("FAIL no file %0s", path); $finish; forever tick(1000); end
		dl = 1; ad = 0; ix = index; tick(4);
		c = $fgetc(fd);
		while(c >= 0) begin
			dt = c[7:0]; wr = 1; tick(1); wr = 0; tick(15);
			if(index[5] == 0) file[ad[13:0]] = c[7:0];
			ad = ad + 1;
			c = $fgetc(fd);
		end
		tick(20);
		dl = 0;
		$fclose(fd);
		if(index[5] == 0) size = ad;       // the tape's; .col and .chr come after it
		tick(20);
	end
endtask

// the K cursor, inverse K, in the display file, 200 frames after a reset at the latest
integer k2, frames, limit = 200;
task cursor(input [8*8:1] who);
	begin
		b0 = 0;
		for(frames = 0; frames < limit && b0 == 0; frames = frames + 5) begin
			tick(5*FRAME);
			bad = {16'd0, ram(16'h400D), ram(16'h400C)};
			if(bad >= 16'h4028 && bad < 16'h7C00) for(i = bad; i < bad + 800; i = i + 1) if(ram(i[15:0]) == 8'hB0) b0 = b0 + 1;
		end
		tick(5*FRAME);
		lines = 0;
		tick(FRAME);
		if(b0 == 0 || lines < 300) begin
			fails = fails + 1;
			$display("FAIL cursor %0s: display file at %h, %0d cursors, %0d lines a frame, pc %h", who, bad[15:0], b0, lines, emu.addr);
			for(i = 16'h4000; i < 16'h43C0; i = i + 32) begin
				$write("  %h:", i[15:0]);
				for(k2 = 0; k2 < 32; k2 = k2 + 1) $write(" %h", ram(i[15:0] + k2[15:0]));
				$write("\n");
			end
			$display("END %0d clocks, %0d failures", n, fails);
			$finish; forever tick(1000);
		end
		$display("ok   cursor %0s: %0d frames, display file at %h, %0d lines a frame", who, frames, bad[15:0], lines);
	end
endtask

// the load patch takes over, copies the file to BASE and hands back to the ROM
task loaded(input [8*8:1] who, input [15:0] base);
	begin
		i = 0;
		while(!emu.tapeloader && i < 40*FRAME) begin tick(1); i = i + 1; end
		i = 0;
		while(emu.tapeloader && i < 40*FRAME) begin tick(1); i = i + 1; end
		bad = 0;
		for(i = 0; i < size; i = i + 1) if(ram(base + i[15:0]) != file[i]) bad = bad + 1;
		if(bad != 0 || emu.tapeloader || emu.tape_addr != size) begin
			fails = fails + 1;
			$display("FAIL load %0s: %0d of %0d bytes wrong, %0d taken", who, bad, size, emu.tape_addr);
		end
		else $display("ok   load %0s: %0d bytes", who, size);
	end
endtask

reg [8*200:1] d, w;
integer       alive;
reg [7:0] want[0:5];
initial begin
	if(!$value$plusargs("d=%s", d)) begin $display("FAIL needs +d"); $finish; end
	void'($value$plusargs("boot=%d", limit));
	w = {d, "/want.hex"};
	$readmemh(w, want);
	@(negedge clk); #1000;
	tick(2*FRAME);                             // the core's own reset (1000000 clocks), then the ROM's RAM test
	cursor("ZX81");
	load({d, "/test.p"}, 8'h41);               // as Main numbers them: the tape, then the colours and the characters
	load({d, "/test.col"}, 8'h21);
	load({d, "/test.chr"}, 8'h61);
	if(!LED_USER) begin fails = fails + 1; $display("FAIL the tape is not ready"); end
	key(8'h3B);                                // LOAD ""
	ps2_key = {~ps2_key[10], 1'b1, 1'b0, 8'h12}; tick(2*FRAME);
	key(8'h4D); key(8'h4D);
	ps2_key = {~ps2_key[10], 1'b0, 1'b0, 8'h12}; tick(2*FRAME);
	ps2_key = {~ps2_key[10], 1'b1, 1'b0, 8'h5A}; tick(4);
	loaded("ZX81", 16'h4009);
	tick(10);
	if(emu.ch81_dat != 8'h2F || !emu.qs) begin fails = fails + 1; $display("FAIL colours %h, characters %b", emu.ch81_dat, emu.qs); end
	ps2_key = {~ps2_key[10], 1'b0, 1'b0, 8'h5A};
	tick(60*FRAME);
	bad = 0;
	for(i = 0; i < 6; i = i + 1) if(ram(16'h6000 + i[15:0]) != want[i]) begin
		bad = bad + 1;
		$display("  %h: %h, wanted %h", 16'h6000 + i[15:0], ram(16'h6000 + i[15:0]), want[i]);
	end
	c = ram(16'h6006);
	alive = 0;
	for(i = 0; i < 8; i = i + 1) begin tick(FRAME/8 + 777); if(ram(16'h6006) != c[7:0]) alive = 1; end
	if(bad != 0 || !alive) begin fails = fails + 1; $display("FAIL program: %0d bytes wrong, running %0d", bad, alive); end
	else $display("ok   program: ROM sum, PSG, low RAM, CHROMA81 and QS CHRS memory");

	status[4] = 1;                             // ZX80; the core resets itself
	tick(2*FRAME);
	cursor("ZX80");
	load({d, "/test.o"}, 8'h01);
	key(8'h1D);                                // LOAD
	ps2_key = {~ps2_key[10], 1'b1, 1'b0, 8'h5A}; tick(4);
	loaded("ZX80", 16'h4000);
	ps2_key = {~ps2_key[10], 1'b0, 1'b0, 8'h5A};
	tick(4*FRAME);
	$display("END %0d clocks, %0d failures", n, fails);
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
	output wire [31:0] joystick_0, output wire [31:0] joystick_1, output wire [10:0] ps2_key, output wire [24:0] ps2_mouse,
	output wire [1:0] buttons, output wire forced_scandoubler, output wire [127:0] status, input wire [15:0] status_menumask,
	inout wire [21:0] gamma_bus,
	output wire ioctl_download, output wire [15:0] ioctl_index, output wire ioctl_wr, output wire [26:0] ioctl_addr, output wire [7:0] ioctl_dout);
assign {joystick_0, joystick_1, buttons, forced_scandoubler, ps2_mouse} = 0;
assign gamma_bus[20:0] = {clk_sys, 20'd0};
assign status         = {96'd0, tb.status};
assign ps2_key        = tb.ps2_key;
assign ioctl_download = tb.dl;
assign ioctl_index    = {8'd0, tb.ix};
assign ioctl_wr       = tb.wr;
assign ioctl_addr     = tb.ad;
assign ioctl_dout     = tb.dt;
endmodule

// the PLLs pass the reference on from the first edge, so that both builds count the same clk_sys
`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked   = ~rst;
endmodule
`else
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked   = 1'b1;
endmodule
module ltc2308_tape(input wire reset, input wire clk, inout wire [3:0] ADC_BUS, output wire dout, output wire active);
assign {dout, active} = 2'b00;              // nothing plugged in
endmodule
`endif
