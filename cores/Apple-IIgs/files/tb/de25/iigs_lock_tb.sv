// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (emu), built twice from this bench: with upstream's text (+define+UP) and with the DE25's (iigs_lock.py). The
// host, the disks, the clocks and the SDRAM are the bench's. A random program of our own (no Apple ROM) runs;
// every 2^15 clocks the running sums of the CPU's bus, the picture, the sound and the disk requests are printed: the two
// builds must print the same lines (iigs_lock.sh). COUNT lines show that each part did something.
`timescale 1ps/1ps
module hps_io #(parameter CONF_STR = "", CONF_STR_BRAM = 0, VDNUM = 1) (
	input clk_sys, inout [45:0] HPS_BUS, inout [35:0] EXT_BUS, inout [21:0] gamma_bus, output forced_scandoubler,
	input [31:0] sd_lba [VDNUM], input [5:0] sd_blk_cnt [VDNUM], input [VDNUM-1:0] sd_rd, sd_wr, output logic [VDNUM-1:0] sd_ack = 0,
	output logic [13:0] sd_buff_addr = 0, output logic [7:0] sd_buff_dout = 0, input [7:0] sd_buff_din [VDNUM], output logic sd_buff_wr = 0,
	output logic [VDNUM-1:0] img_mounted = 0, output logic img_readonly = 0, output logic [63:0] img_size = 0, output logic [32:0] TIMESTAMP = 0,
	output [1:0] buttons, output logic [127:0] status = 0, input [15:0] status_menumask, input [127:0] status_in, input status_set,
	output logic [10:0] ps2_key = 0, output logic [24:0] ps2_mouse = 0, input [2:0] ps2_kbd_led_status, ps2_kbd_led_use,
	output logic [31:0] joystick_0 = 0, joystick_1 = 0, output logic [15:0] joystick_l_analog_0 = 0, joystick_l_analog_1 = 0,
	output logic [7:0] paddle_0 = 0, paddle_1 = 0, paddle_2 = 0, paddle_3 = 0,
	output logic ioctl_download = 0, ioctl_wr = 0, output logic [26:0] ioctl_addr = 0, output logic [7:0] ioctl_dout = 0, output [15:0] ioctl_index,
	input ioctl_wait, output [7:0] uart_mode, output [31:0] uart_speed
);
assign forced_scandoubler = 0, buttons = 0, ioctl_index = 0, uart_mode = 0, uart_speed = 0;
assign gamma_bus[20:0] = 0;      // no gamma table
logic [7:0] img [longint];       // {slot, byte}
logic [7:0] rom [0:262143], f35 [0:79359], f525 [0:54783];
int seed, reads = 0, writes = 0, n;
logic [127:0] st;
string dir, name;
function automatic logic [7:0] at(int s, longint a);
	longint k = {28'(s), 36'(a)};
	if (img.exists(k)) return img[k];
	if (s == 2 && a < 79360) return f35[a];
	if (s == 3 && a < 54784) return f525[a];
	return 8'((a >> 9) * 37 + a * 11 + (a >> 3) + s);
endfunction
task automatic mount(int s, bit ro, longint size);
	@(posedge clk_sys); img_size <= size; img_readonly <= ro; img_mounted <= 9'(1 << s);
	repeat (4) @(posedge clk_sys); img_mounted <= 0;
	repeat (20) @(posedge clk_sys);
endtask
initial begin                                                          // the disks
	forever begin
		@(posedge clk_sys);
		for (int s = 0; s < VDNUM; s++) if (sd_rd[s] | sd_wr[s]) begin
			automatic bit w = sd_wr[s];
			automatic longint b;
			automatic int len;
			repeat (300) @(posedge clk_sys);
			if (!(sd_rd[s] | sd_wr[s])) break;                       // withdrawn
			w = sd_wr[s]; b = longint'(sd_lba[s]) * 512; len = (int'(sd_blk_cnt[s]) + 1) * 512;
			sd_ack[s] <= 1; repeat (4) @(posedge clk_sys);
			for (int i = 0; i < len; i++) begin
				sd_buff_addr <= 14'(i); if (!w) begin sd_buff_dout <= at(s, b + i); sd_buff_wr <= 1; end
				@(posedge clk_sys) sd_buff_wr <= 0; repeat (6) @(posedge clk_sys);
				if (w) begin img[{28'(s), 36'(b + i)}] = sd_buff_din[s]; lock_tb.disk(sd_buff_din[s]); end
			end
			if (w) writes++; else reads++;
			sd_ack[s] <= 0; repeat (20) @(posedge clk_sys);
			break;
		end
	end
end
always @(posedge clk_sys) if (status_set) status <= status_in;         // Main writes the menu back
initial begin
	if (!$value$plusargs("dir=%s", dir) || !$value$plusargs("rom=%s", name) || !$value$plusargs("status=%h", st) || !$value$plusargs("seed=%d", seed)) $fatal(1, "arguments");
	n = $urandom(seed);
	$readmemh({dir, "/", name, ".hex"}, rom); $readmemh({dir, "/d35.hex"}, f35); $readmemh({dir, "/d525.hex"}, f525);
	status = st; ioctl_download = 1;                                   // in reset from the start: upstream's text does not wait for the SDRAM
	#(64'd400_000_000);                                                // past the DE25's SDRAM start-up
	repeat (10) @(posedge clk_sys);
	for (int i = 0; i < 262144; i++) if ((i >= 'h10000 && i < 'h30000) || i >= 'h3F000) begin     // the program's banks and the vectors
		ioctl_addr <= 27'(i); ioctl_dout <= rom[i]; ioctl_wr <= 1; @(posedge clk_sys) ioctl_wr <= 0;
		repeat (2) @(posedge clk_sys);
		while (ioctl_wait) @(posedge clk_sys);
	end
	repeat (20) @(posedge clk_sys); ioctl_download <= 0; repeat (100) @(posedge clk_sys);
	TIMESTAMP <= {1'b1, 32'h5A3C1234};
	mount(0, 0, 64'd2097152); mount(1, 1, 64'd819200); mount(2, 0, 64'd79360); mount(3, 0, 64'd54784);
	forever begin                                                      // a player: letters, the mouse, the stick
		repeat (20000 + $urandom % 20000) @(posedge clk_sys);
		case ($urandom % 4)
			0, 1: ps2_key <= {~ps2_key[10], ~ps2_key[9], 1'b0, 8'(ps2_key[9] ? ps2_key[7:0] : 8'h15 + 8'($urandom % 6) * 8)};
			2: ps2_mouse <= {~ps2_mouse[24], 8'($urandom % 9), 8'($urandom % 9), 8'h08 | 8'($urandom % 2)};
			3: begin joystick_0 <= $urandom & 32'hFF; joystick_l_analog_0 <= 16'($urandom); end
		endcase
	end
end
endmodule

module ltc2308 #(parameter NUM_CH = 1, ADC_RATE = 1, CLK_RATE = 1) (input reset, clk, inout [3:0] ADC_BUS, output dout_sync, output [11:0] dout);
assign dout_sync = 0, dout = 0, ADC_BUS = 'Z;       // no add-on
endmodule
`ifdef UP
module pll (input refclk, rst, output outclk_0, outclk_1, outclk_2, outclk_3, outclk_4, locked);
assign outclk_0 = lock_tb.c114, outclk_1 = 0, outclk_2 = 0, outclk_3 = lock_tb.c28, outclk_4 = lock_tb.csys, locked = lock_tb.lock;
endmodule
module mt32pi (input CLK_AUDIO, CLK_VIDEO, CE_PIXEL, VGA_VS, VGA_DE, input [6:0] USER_IN, output [6:0] USER_OUT, input reset, midi_tx, output midi_rx,
	output [15:0] mt32_i2s_r, mt32_i2s_l, output mt32_available, input mt32_mode_req, input [1:0] mt32_rom_req, input [7:0] mt32_sf_req,
	output [7:0] mt32_mode, mt32_rom, mt32_sf, output mt32_newmode, mt32_lcd_en, mt32_lcd_pix, mt32_lcd_update);
assign USER_OUT = '1, midi_rx = 1, mt32_i2s_r = 0, mt32_i2s_l = 0, mt32_available = 0;
endmodule
// upstream's rtl/dpram_bram.vhd: two clocks, port enables, the new word on the port that writes it
module bram #(parameter width_a = 8, widthad_a = 10) (
	input clock_a, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input enable_a = 1'b1, input wren_a = 1'b0, output logic [width_a-1:0] q_a = 0,
	input clock_b = 1'b0, input [widthad_a-1:0] address_b = '0, input [width_a-1:0] data_b = '0, input enable_b = 1'b1, input wren_b = 1'b0, output logic [width_a-1:0] q_b = 0);
logic [width_a-1:0] mem [0:2**widthad_a-1];
always @(posedge clock_a) if (enable_a) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; end
always @(posedge clock_b) if (enable_b) begin if (wren_b) mem[address_b] <= data_b; q_b <= wren_b ? data_b : mem[address_b]; end
endmodule
`else
module de25_pll_core (input refclk, rst, output outclk_0, outclk_1, outclk_2, outclk_3, locked);
assign outclk_0 = lock_tb.c114, outclk_1 = lock_tb.c28, outclk_2 = lock_tb.csys, outclk_3 = lock_tb.c114, locked = lock_tb.lock & ~rst;
endmodule
module de25_rst_sync (input clk, src, output q);
assign q = src;
endmodule
`endif

module lock_tb;
localparam int T = 8730;
bit c114 = 0, c28 = 0, csys = 0, c50 = 0, lock = 0;     // c50: a power-up counter's only
int tick = 0;
initial begin #T; forever begin                      // no edge at time 0: Verilator may miss it
	c114 = 1; if (tick % 4 == 0) c28 = 1; if (tick % 4 == 2) c28 = 0; if (tick % 8 == 0) csys = 1; if (tick % 8 == 4) csys = 0;
	c50 = 1; tick++; #(T/2) c114 = 0; c50 = 0; #(T - T/2);      // few points in time, or the simulation crawls
end end
initial #1000001 lock = 1;

wire [45:0] hb; wire [12:0] a; wire [1:0] ba; wire [15:0] dq; wire dqml, dqmh, ncs, nwe, nras, ncas, cke, sdclk, cv, ce, hs, vs, de, txd;
wire [7:0] r, g, b; wire [15:0] al, ar; wire [3:0] adc; wire led;
/* verilator lint_off PINMISSING */
emu emu (.CLK_50M(c50), .RESET(1'b0), .HPS_BUS(hb), .CLK_VIDEO(cv), .CE_PIXEL(ce), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .LED_USER(led), .CLK_AUDIO(c50), .AUDIO_L(al), .AUDIO_R(ar), .ADC_BUS(adc), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .SDRAM_CLK(sdclk), .SDRAM_CKE(cke), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQ(dq),
	.SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs), .SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nWE(nwe),
	.UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .UART_TXD(txd), .USER_IN(7'h7F), .OSD_STATUS(1'b0));

// the chip as the controller sees it, without delays: iigs_sdram.sh holds the controller against the strict one
logic [15:0] mem [0:16777215]; logic [12:0] row [4]; logic [15:0] dqo = 0; bit dqoe = 0; bit [23:0] ra = 0; int rc = 99, chiperr = 0, nact = 0, nref = 0;
always @(posedge c114) begin
	automatic logic [23:0] ad = {ba, row[ba], a[8:0]};
	rc <= rc < 99 ? rc + 1 : 99;
	dqoe <= rc >= 2 && rc <= 9; if (rc >= 2 && rc <= 9) dqo <= mem[{ra[23:3], 3'(int'(ra[2:0]) + rc - 2)}];
	if (!ncs) case ({nras, ncas, nwe})
		3'b011: begin row[ba] <= a; nact++; end
		3'b001: nref++;
		3'b101: begin ra <= ad; rc <= 1; if (rc < 8) chiperr++; end
		3'b100: begin if (!emu.sdram.dq_oe || rc < 8) chiperr++; if (!dqml) mem[ad][7:0] <= emu.sdram.dq_out[7:0]; if (!dqmh) mem[ad][15:8] <= emu.sdram.dq_out[15:8]; end
		default: ;
	endcase
end
assign dq = dqoe ? dqo : 16'hzzzz;

// ---- the sums ----
longint h_bus = 1, h_vid = 1, h_aud = 1, h_dsk = 1, h_io = 1;
int c_cpu = 0, c_wr = 0, c_lit = 0, c_vs = 0, c_aud = 0, c_flp = 0, c_stall = 0, c_slow = 0, c_loop = 0, c_acc = 0, clocks = 0, pairs = 0;
int END = 40000000, T0 = -1, TN = 400;
logic vs_d = 0; logic [15:0] al_d = 0; logic [9:0] seen = 0;
logic [255:0] pages = 0;
function automatic longint mix(longint h, longint v); return ({h[58:0], h[63:59]} ^ v) * 64'h9E3779B97F4A7C15; endfunction
function automatic void disk(logic [7:0] d); h_dsk = mix(h_dsk, longint'(d)); endfunction
wire run = ~emu.reset;
initial begin #1000 emu.sys_tgl_ce = 0; emu.sys_tgl_v = 0; emu.ce_pix = 0; end     // as they power up: Verilator shows upstream's text a false edge at time 0
initial begin void'($value$plusargs("clocks=%d", END)); void'($value$plusargs("t0=%d", T0)); void'($value$plusargs("tn=%d", TN)); end
always @(negedge csys) begin
	clocks++;
	if (run) begin
		h_bus = mix(h_bus, {17'd0, emu.addr_bus, emu.phi2 | emu.we ? emu.iigs_dout : 8'd0, emu.we, emu.phi2, emu.phi2 ? emu.iigs.cpu_din : 8'd0, emu.mem_stall, 4'd0});    // data only where somebody takes it: behind a refresh
		// the SDRAM's word may reach the CPU's input one clock later than upstream's, long before phi2 (de25/NOTES.md, "SDRAM")
		if (emu.phi2) begin
			c_cpu++; if (emu.we) c_wr++; if (emu.we && emu.iigs.slowram_ce) c_slow++;
			if (emu.accel_active) c_acc++;
			pages[emu.addr_bus[15:8]] = 1;
			if (emu.addr_bus == 24'hFFF200) c_loop++;
		end
		if (emu.mem_stall) c_stall++;
	end
	h_aud = mix(h_aud, {31'd0, led, al, ar});
	if (al != al_d) c_aud++; al_d = al;
	h_dsk = mix(h_dsk, {14'd0, emu.sd_rd, emu.sd_wr, emu.bk_sd_rd, emu.bk_sd_wr, emu.sd_lba[2][14:0] ^ emu.sd_lba[3][14:0] ^ emu.sd_lba[5][14:0], emu.sd_lba[0][14:0]});
	h_io = mix(h_io, {61'd0, txd, emu.floppy_motor_on, emu.floppy35_motor_on});
	if (emu.floppy_motor_on | emu.floppy35_motor_on) c_flp++;
	if (T0 >= 0 && clocks >= T0 && clocks < T0 + TN) $display("SUM %0d H %0d V %0d va %h vd %h rgb %h%h%h reset %b addr %h out %h in %h we %b phi2 %b stall %b lba %h", clocks, emu.iigs.H, emu.iigs.V, emu.iigs.video_addr, emu.iigs.video_data, r, g, b, emu.reset, emu.addr_bus,
		emu.iigs_dout, emu.iigs.cpu_din, emu.we, emu.phi2, emu.mem_stall, emu.sd_lba[0]);
	if (clocks % 32768 == 0) $display("SUM %0d bus %h vid %h aud %h dsk %h io %h cycles %0d", clocks, h_bus, h_vid, h_aud, h_dsk, h_io, c_cpu);
	if (clocks == END) begin
		$display("COUNT cycles %0d writes %0d slow %0d calls %0d pages %0d fast %0d stalls %0d sound %0d lit %0d frames %0d motor %0d reads %0d dwrites %0d", c_cpu, c_wr, c_slow, c_loop,
			$countones(pages), c_acc, c_stall, c_aud, c_lit, c_vs, c_flp, emu.hps_io.reads, emu.hps_io.writes);
		$display("CHIPERRORS %0d", nact < 1000 || nref < 1000 ? -1 : chiperr);
		$finish;
	end
end
always @(negedge cv) if (ce) begin
	h_vid = mix(h_vid, {37'd0, r, g, b, hs, vs, de});
	if (de && {r, g, b} != 0) c_lit++;
	if (vs && !vs_d) c_vs++; vs_d = vs;
end
endmodule
