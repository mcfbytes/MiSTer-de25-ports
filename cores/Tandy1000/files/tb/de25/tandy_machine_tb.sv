// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (emu) with a stand-in host, plain clocks and a model of the SDRAM chip, one text a build: tandy_machine.sh
// builds the DE10's and the DE25's and compares what this prints. "S" lines are sums over bus, picture and sound since the
// program's first report on port 378h; the last lines count the work done, and a run with too little of it is BAD.
`timescale 1ns/1ps

// not strict: tandy_sdram_tb.sv checks the chip's rules
module sdram_chip (input wire clk, input wire cs, input wire ras, input wire cas, input wire we, input wire [12:0] a,
	input wire [1:0] ba, input wire [1:0] dqm, inout wire [15:0] dq);
	reg [15:0] mem [0:(1<<24)-1];
	reg [12:0] row [0:3];
	reg [15:0] q = 16'd0, r1 = 16'd0, dq_d = 16'd0;
	reg oe = 1'b0, v1 = 1'b0, ck = 1'b0;
	reg [20:0] cmd_d = '1;
	int reads = 0, writes = 0, refs = 0;
	// pins 3 ns after the FPGA's edge, the clock 2 ns (the DE10's clock has no phase of its own); data from tAC after the second edge on
	wire [20:0] cmd = {cs, ras, cas, we, a, ba, dqm};
	always @(cmd) cmd_d <= #3 cmd;
	always @(dq)  dq_d  <= #3 dq;
	always @(clk) ck    <= #2 clk;
	assign dq = oe ? q : 16'hZZZZ;
	wire [1:0] b = cmd_d[3:2];
	wire [23:0] key = {b, row[b], cmd_d[12:4]};
	always @(posedge ck) begin
		v1 <= 1'b0;
		q  <= #6 r1;
		oe <= #6 v1;
		case (cmd_d[20:17])
		4'b0011: row[b] <= cmd_d[16:4];
		4'b0101: begin v1 <= 1'b1; r1 <= mem[key]; reads++; end
		4'b0100: begin
			writes++;
			if (!cmd_d[0]) mem[key][7:0]  <= dq_d[7:0];
			if (!cmd_d[1]) mem[key][15:8] <= dq_d[15:8];
		end
		4'b0001: refs++;
		default: ;
		endcase
	end
endmodule

// the host: loads the program as the Tandy BIOS file, sets the menu, and clears video memory with a reset, as upstream does
module hps_io #(parameter CONF_STR = "", PS2DIV = 0, PS2WE = 0, WIDE = 0) (
	input  wire         clk_sys,
`ifdef MISTER_DE25
	inout  wire  [45:0] HPS_BUS,
`else
	inout  wire  [48:0] HPS_BUS,
`endif
	inout  wire  [35:0] EXT_BUS,
	inout  wire  [21:0] gamma_bus,
	output wire         forced_scandoubler,
	output wire   [1:0] buttons,
	output reg  [127:0] status,
	input  wire  [15:0] status_menumask,
	input  wire         ps2_kbd_clk_in, input wire ps2_kbd_data_in,
	output wire         ps2_kbd_clk_out, output wire ps2_kbd_data_out,
	output wire         ps2_mouse_clk_out, output wire ps2_mouse_data_out,
	input  wire         ps2_mouse_clk_in, input wire ps2_mouse_data_in,
	output wire  [31:0] joystick_0, output wire [31:0] joystick_1,
	output wire  [15:0] joystick_l_analog_0, output wire [15:0] joystick_l_analog_1,
	output reg          ioctl_download, output wire [15:0] ioctl_index, output reg ioctl_wr,
	output reg   [26:0] ioctl_addr, output reg [15:0] ioctl_dout, input wire ioctl_wait
);
	assign forced_scandoubler = 1'b0;
	assign buttons = 2'b00;
	assign {ps2_kbd_clk_out, ps2_kbd_data_out, ps2_mouse_clk_out, ps2_mouse_data_out} = 4'hF;
	assign joystick_0 = 32'h10;
	assign joystick_1 = 32'h02;
	assign joystick_l_analog_0 = 16'h2040;
	assign joystick_l_analog_1 = 16'hE010;
	assign ioctl_index = 16'd1;
	assign EXT_BUS[35:33] = 3'b000;
	assign EXT_BUS[31:16] = 16'd0;
`ifdef MISTER_DE25
	assign gamma_bus[20:0] = 21'd0;        // upstream's text drives these bits itself
`endif
	reg [63:0] menu;
	int f;
	reg [15:0] ad, d;
	initial begin
		menu = 64'd0;
		void'($value$plusargs("menu=%h", menu));
		status = 128'(menu | 64'h80);       // bit 7: no boot picture
		ioctl_download = 1'b0; ioctl_wr = 1'b0; ioctl_addr = '0; ioctl_dout = '0;
		repeat (20) @(negedge clk_sys);
		wait (ioctl_wait === 1'b1);         // the loader's reset
		wait (ioctl_wait === 1'b0);
		repeat (100) @(negedge clk_sys);
		ioctl_download = 1'b1;
		repeat (10) @(negedge clk_sys);
		f = $fopen("rom.hex", "r");
		while ($fscanf(f, "%h %h", ad, d) == 2) begin
			while (ioctl_wait) @(negedge clk_sys);
			ioctl_addr = 27'(ad); ioctl_dout = d; ioctl_wr = 1'b1;
			@(negedge clk_sys) ioctl_wr = 1'b0;
			@(negedge clk_sys);
		end
		while (ioctl_wait) @(negedge clk_sys);
		ioctl_download = 1'b0;
		repeat (100) @(negedge clk_sys);
		status[0] = 1'b1;
		repeat (100) @(negedge clk_sys);
		status[0] = 1'b0;
	end
endmodule

module tandy_machine_tb;
	// both PLLs' outputs; the picture's clocks have no fixed phase to the machine's
	reg c50 = 1'b0, c100 = 1'b0, c28 = 1'b0, c57 = 1'b0, csd = 1'b0, clate = 1'b0, lock = 1'b0;
	initial forever begin c100 = 1'b1; c50 = 1'b1; #5 c100 = 1'b0; #5 c100 = 1'b1; c50 = 1'b0; #5 c100 = 1'b0; #5; end
	initial begin #16.016; forever begin csd = 1'b1; #10 csd = 1'b0; #10; end end
	initial begin #3.1; forever begin c57 = 1'b1; c28 = 1'b1; #8.73 c57 = 1'b0; #8.73 c57 = 1'b1; c28 = 1'b0; #8.73 c57 = 1'b0; #8.73; end end
	initial begin #7.465; forever begin clate = 1'b1; #8.73 clate = 1'b0; #8.73; end end
	initial begin #1000 @(negedge c50) lock = 1'b1; end

	wire clk_video, ce_pixel, hs, vs, de, sclk, ncs, nras, ncas, nwe, dqml, dqmh;
	wire [7:0] vr, vg, vb;
	wire [15:0] al, ar, dq;
	wire [12:0] sa;
	wire [1:0] sba;
	reg rst = 1'b1;
	initial #500 rst = 1'b0;
	emu emu (.CLK_50M(c50), .RESET(rst), .CLK_VIDEO(clk_video), .CE_PIXEL(ce_pixel), .VGA_R(vr), .VGA_G(vg), .VGA_B(vb),
		.VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar), .SDRAM_CLK(sclk), .SDRAM_A(sa), .SDRAM_BA(sba),
		.SDRAM_DQ(dq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs), .SDRAM_nCAS(ncas), .SDRAM_nRAS(nras),
		.SDRAM_nWE(nwe), .UART_CTS(1'b1), .UART_RXD(1'b1), .UART_DSR(1'b1), .SD_MISO(1'b1), .SD_CD(1'b1), .USER_IN(7'h7F));
	sdram_chip chip (.clk(sclk), .cs(ncs), .ras(nras), .cas(ncas), .we(nwe), .a(sa), .ba(sba), .dqm({dqmh, dqml}), .dq(dq));

	function automatic logic [63:0] mix(input logic [63:0] h, input logic [63:0] v);
		h = (h ^ v) * 64'h9E3779B97F4A7C15;
		return h ^ (h >> 29);
	endfunction

	// every bus cycle, as its command ends; T is the time, printed so that a wait state more would show
	int ms = 200, trace = 0, all = 0;     // +trace=N prints the first N bus cycles from the reset on
	logic [63:0] hb = 64'd1, hp = 64'd1, ha = 64'd1;
	int cycles = 0, reports = 0, bad = 0, irqs = 0, iow = 0, ems = 0, vid = 0;
	reg go = 1'b0, armed = 1'b0;
	reg [3:0] cmd0 = 4'hF;
	reg [19:0] a0;
	reg [7:0] d0;
	wire [3:0] cmd = {emu.u_CHIPSET.memory_read_n, emu.u_CHIPSET.memory_write_n, emu.u_CHIPSET.io_read_n, emu.u_CHIPSET.io_write_n};
	always @(negedge c50) begin
		if (cmd0 != 4'hF && cmd == 4'hF && !emu.reset_cpu) begin
			if (go) begin
				cycles++; hb = mix(hb, {32'd0, cmd0, a0, d0});
				if (cycles % 4096 == 0) $display("S bus %0d %h T %0d", cycles, hb, int'($realtime / 20.0));
			end
			if (all++ < trace) $display("t %h %h %h %0d", cmd0, a0, d0, int'($realtime / 20.0));
			if (!cmd0[0]) iow++;
			if (!cmd0[0] && a0[15:0] == 16'h0020 && d0 == 8'h20) irqs++;
			if (!cmd0[1] && a0[15:2] == 14'h0098) ems++;
			if (!cmd0[2] && (a0[19:15] == 5'b10111 || a0[19:17] == 3'b100)) vid++;
			if (!cmd0[0] && a0[15:0] == 16'h0378) begin
				reports++; go = 1'b1;
				if (d0 != 8'd0) begin bad++; $display("the program counts %0d errors", d0); end
			end
		end
		cmd0 = cmd; a0 = emu.u_CHIPSET.address; d0 = emu.u_CHIPSET.internal_data_bus;
	end

	// every pixel of whole frames: colour, enable and sync
	int frames = 0, lit = 0, part = 0, pixels = 0;       // whole frames only: the end cuts the two texts' clocks at other places
	reg vs0 = 1'b0;
	always @(posedge clk_video) if (ce_pixel) begin
		if (vs && !vs0) begin
			if (go) begin
				if (armed) begin frames++; lit += part; $display("S picture %0d %0d %h", frames, pixels, hp); end
				armed = 1'b1; pixels = 0; part = 0; hp = 64'd1;
			end
		end
		vs0 = vs;
		if (armed) begin
			pixels++; hp = mix(hp, {37'd0, hs, vs, de, vr, vg, vb});
			if (de && {vr, vg, vb} != 24'd0) part++;
		end
	end

	// the sound every 1024 clocks, and how often each source moved
	int n = 0, moved = 0, m_opl = 0, m_cms = 0, m_tandy = 0, m_spk = 0;
	logic [15:0] al0 = 0, o0 = 0, c0 = 0;
	logic [10:0] t0 = 0;
	logic s0 = 0;
	always @(negedge c50) if (go) begin
		if (al != al0) moved++;
		if (emu.jtopl2_snd_e != o0) m_opl++;
		if (emu.cms_l_snd_e != c0) m_cms++;
		if (emu.tandy_snd_e != t0) m_tandy++;
		if (emu.speaker_out != s0) m_spk++;
		al0 = al; o0 = emu.jtopl2_snd_e; c0 = emu.cms_l_snd_e; t0 = emu.tandy_snd_e; s0 = emu.speaker_out;
		if (n % 64 == 0) ha = mix(ha, {32'd0, al, ar});
		n++;
		if (n % 262144 == 0) $display("S sound %0d %h", n / 262144, ha);
	end

	initial begin
		void'($value$plusargs("ms=%d", ms));
		void'($value$plusargs("trace=%d", trace));
		repeat (ms) #1_000_000;
		$display("%0d ms: %0d bus cycles, %0d reports, %0d with errors, %0d timer interrupts, %0d I/O writes, %0d EMS and %0d video accesses",
			ms, cycles, reports, bad, irqs, iow, ems, vid);
		$display("%0d frames, %0d lit pixels; sound moved %0d times: OPL2 %0d, C/MS %0d, Tandy %0d, speaker %0d; chip: %0d reads, %0d writes",
			
			frames, lit, moved, m_opl, m_cms, m_tandy, m_spk, chip.reads, chip.writes);
		$display("%0d refreshes", chip.refs);        // six more at power-up in the DE25's text: not compared
		if (bad == 0 && reports >= 4 && irqs > 8 && ems > 20 && vid > 3000 && frames >= 2 && lit > 100000 && m_opl > 1000 && m_cms > 20
			&& m_tandy > 20 && m_spk > 20) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
