// SPDX-License-Identifier: GPL-3.0-or-later
// The whole Saturn core (Saturn.sv's emu) with the board's clocks and memories, running sat_core_prog.py's SH-2 program
// from the BIOS slot (sat_core.sh, Verilator): every memory the port moved is reached by the machine's own CPU.
`timescale 1ps/1ps

// stands for sys/hps_io.sv: it loads the program as Main loads boot.rom, then lets go
module hps_io #(parameter CONF_STR = "", WIDE = 0, VDNUM = 1) (
	input clk_sys, inout [383:0] HPS_BUS, inout [35:0] EXT_BUS, inout [21:0] gamma_bus,
	output [13:0] joystick_0, joystick_1, joystick_2, joystick_3, joystick_4,
	output [15:0] joystick_l_analog_0, joystick_l_analog_1, joystick_r_analog_0, joystick_r_analog_1,
	output [7:0] joystick_lt_analog_0, joystick_rt_analog_0, joystick_lt_analog_1, joystick_rt_analog_1,
	output [1:0] buttons, output forced_scandoubler, input new_vmode,
	output [127:0] status, input [127:0] status_in, input status_set, input [15:0] status_menumask,
	output reg ioctl_download, output reg [7:0] ioctl_index, output ioctl_upload, input ioctl_upload_req, input [7:0] ioctl_upload_index,
	output reg [25:0] ioctl_addr, output reg [15:0] ioctl_dout, input [15:0] ioctl_din, output reg ioctl_wr, output ioctl_rd, input ioctl_wait,
	input [31:0] sd_lba [VDNUM], input [VDNUM-1:0] sd_rd, sd_wr, output [VDNUM-1:0] sd_ack, output [7:0] sd_buff_addr, output [15:0] sd_buff_dout,
	input [15:0] sd_buff_din [VDNUM], output sd_buff_wr, output [1:0] img_mounted, output img_readonly, output [63:0] img_size,
	output [15:0] sdram_sz, output [10:0] ps2_key, input [2:0] ps2_kbd_led_status, ps2_kbd_led_use, output [24:0] ps2_mouse,
	output [15:0] ps2_mouse_ext, output [64:0] RTC, input info_req, input [7:0] info
);
reg [15:0] prog [0:16383]; integer i, n = 1024;
localparam [127:0] ST = 128'd2 << 33;     // region USA: 60 Hz
assign status = ST, ioctl_upload = 0, ioctl_rd = 0, sd_ack = 0, img_mounted = 0, buttons = 0, sdram_sz = 16'h8003, RTC = 0, EXT_BUS[35:32] = 0, EXT_BUS[31:16] = 0;
initial begin
	for (i = 0; i < 16384; i = i + 1) prog[i] = 0;
	$readmemh("prog.hex", prog);
	for (i = 1024; i < 16384; i = i + 1) if (prog[i] != 0) n = i + 1;
	ioctl_download = 0; ioctl_index = 0; ioctl_addr = 0; ioctl_dout = 0; ioctl_wr = 0;
	#30000000; @(posedge clk_sys); ioctl_download <= 1; repeat (20) @(posedge clk_sys);
	for (i = 0; i < n; i = i + 1) begin
		while (ioctl_wait) @(posedge clk_sys);
		ioctl_addr <= i * 2; ioctl_dout <= {prog[i][7:0], prog[i][15:8]}; ioctl_wr <= 1; @(posedge clk_sys); ioctl_wr <= 0; repeat (6) @(posedge clk_sys);
	end
	repeat (100) @(posedge clk_sys); ioctl_download <= 0;
	$display("the program is loaded, %0d us", $time / 1000000);
end
endmodule

module sat_core_mem #(parameter integer LAT = 232000) (
	input clk, input [28:0] ad, input [7:0] bl, input rd, we, input [63:0] di, input [7:0] be, output busy, output reg [63:0] q, output reg v
);
reg [63:0] mem [0:(1<<23)-1]; reg [28:0] qa [0:15]; reg [7:0] qn [0:15]; time qt [0:15]; reg [3:0] wp = 0, rp = 0; integer n = 0, b = 0, k, wrs = 0, rds = 0;
reg cal = 0; initial begin q = 0; v = 0; #20000000; cal = 1; end
assign busy = !cal || n >= 8;
always @(posedge clk) begin
	v <= 0;
	if (n > 0 && $time >= qt[rp]) begin
		v <= 1; q <= mem[23'(qa[rp] + 29'(b))];
		if (b + 1 == int'(qn[rp])) begin b = 0; rp = rp + 1; n = n - 1; end else b = b + 1;
	end
	if (!busy && we) begin wrs = wrs + 1; for (k = 0; k < 8; k = k + 1) if (be[k]) mem[ad[22:0]][8*k +: 8] = di[8*k +: 8]; end
	if (!busy && rd) begin rds = rds + 1; qa[wp] = ad; qn[wp] = bl; qt[wp] = $time + LAT - 1000; wp = wp + 1; n = n + 1; end
end
endmodule

// de25/rtl/ram_a5.vhd's wrappers: the framebuffers' RAM and the backup RAM's buffer
module spram #(parameter addr_width = 8, data_width = 8) (input clock, input [addr_width-1:0] address, input [data_width-1:0] data, input wren, output reg [data_width-1:0] q);
reg [data_width-1:0] m [0:(1<<addr_width)-1];
always @(posedge clock) begin if (wren) m[address] <= data; q <= wren ? data : m[address]; end
endmodule

module dpram_dif #(parameter addr_width_a = 8, data_width_a = 8, addr_width_b = 8, data_width_b = 8) (
	input clock, input [addr_width_a-1:0] address_a, input [data_width_a-1:0] data_a, input wren_a, output reg [data_width_a-1:0] q_a,
	input [addr_width_b-1:0] address_b, input [data_width_b-1:0] data_b, input wren_b, output reg [data_width_b-1:0] q_b
);
reg [data_width_a-1:0] m [0:(1<<addr_width_a)-1];
always @(posedge clock) begin
	if (wren_a) m[address_a] <= data_a;
	if (wren_b) m[address_b] <= data_b;
	q_a <= wren_a ? data_a : m[address_a]; q_b <= wren_b ? data_b : m[address_b];
end
endmodule

module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 0, width_b = 1, widthad_b = 1,
	numwords_b = 0, width_byteena_a = 1, byte_size = 8, outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "",
	lpm_type = "") (input clock0, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a,
	input [width_byteena_a-1:0] byteena_a, output reg [width_a-1:0] q_a, input [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] m [0:(1<<widthad_a)-1]; integer i;
initial begin
	for (i = 0; i < (1 << widthad_a); i = i + 1) m[i] = 0;
	if (init_file != "" && init_file != " " && init_file != "UNUSED") $readmemh({init_file, ".hex"}, m);
end
always @(posedge clock0) begin
	if (operation_mode != "ROM" && wren_a) for (i = 0; i < width_byteena_a; i = i + 1) if (byteena_a[i]) m[address_a][i*byte_size +: byte_size] <= data_a[i*byte_size +: byte_size];
	q_a <= m[address_a]; q_b <= width_b'(m[widthad_a'(address_b)]);
end
endmodule

// an SDRAM's data and order of commands, its words RT late; the chip's time limits are sat_sdram.sh's (its model's
// overlapping delays do not run in Verilator)
module sat_core_chip #(parameter CHIP = 0, parameter integer DLY = 3000) (
	input clk, cs, ras_n, cas_n, we_n, input [1:0] ba, input [12:0] a, input [1:0] dqm, input [15:0] d, output reg [15:0] q, output reg q_en
);
localparam RB = 6;
reg [15:0] mem [0:(1<<18)-1]; reg [12:0] row [0:3]; reg open [0:3]; reg [15:0] w [0:3]; reg v [0:3]; integer errors = 0, k;
reg c1 = 0, c2 = 0, c3 = 0, v1 = 0, v2 = 0; reg [15:0] w1 = 0, w2 = 0;
initial begin q = 0; q_en = 0; for (k = 0; k < 4; k = k + 1) begin open[k] = 0; w[k] = 0; v[k] = 0; end end
// every row of the chip: the longest time between two ACTIVEs, by bank; rows never opened are not counted
time la [0:(4<<RB)-1], ag [0:3]; integer ar; initial begin for (ar = 0; ar < (4 << RB); ar = ar + 1) la[ar] = 0; for (ar = 0; ar < 4; ar = ar + 1) ag[ar] = 0; end
task aged(input [1:0] b, input [RB-1:0] r); begin if (la[{b, r}] != 0 && $time - la[{b, r}] > ag[b]) ag[b] = $time - la[{b, r}]; la[{b, r}] = $time; end endtask
task ages(input string s); begin
	for (ar = 0; ar < (4 << RB); ar = ar + 1) if (la[ar] != 0 && $time - la[ar] > ag[ar >> RB]) ag[ar >> RB] = $time - la[ar];
	$display("%0s: the longest time a row was not opened, by bank, us: %0d %0d %0d %0d", s, ag[0] / 1000000, ag[1] / 1000000, ag[2] / 1000000, ag[3] / 1000000);
	for (ar = 0; ar < 4; ar = ar + 1) if (ag[ar] > 64000000000) begin errors = errors + 1; $display("FAIL %0s, bank %0d: a row waits more than 64 ms", s, ar); end
end endtask
always @(clk) c1 <= #(DLY) clk;
always @(c1) c2 <= #(DLY) c1;
always @(c2) c3 <= #(DLY) c2;                // 3 x DLY after the edge before the one that takes it: tAC and the round trip
always @(posedge clk) begin
	w[0] = w[1]; v[0] = v[1]; w[1] = w[2]; v[1] = v[2]; w[2] = w[3]; v[2] = v[3]; v[3] = 0;
	if (cs == CHIP[0]) case ({ras_n, cas_n, we_n})
	3'b011: begin if (open[ba]) errors = errors + 1; open[ba] = 1; row[ba] = a; aged(ba, a[5:0]); if (a[12:6] != 0) errors = errors + 1; end
	3'b101: begin
		if (!open[ba]) errors = errors + 1;
		w[2] = mem[{ba, row[ba][5:0], a[9:0]}]; w[3] = mem[{ba, row[ba][5:0], a[9:0] ^ 10'd1}]; v[2] = 1; v[3] = 1; if (a[10]) open[ba] = 0;   // CAS latency 3
	end
	3'b100: begin
		if (!open[ba]) errors = errors + 1;
		if (!dqm[0]) mem[{ba, row[ba][5:0], a[9:0]}][7:0] = d[7:0];
		if (!dqm[1]) mem[{ba, row[ba][5:0], a[9:0]}][15:8] = d[15:8];
		if (a[10]) open[ba] = 0;
	end
	3'b010: for (k = 0; k < 4; k = k + 1) if (a[10] || ba == k[1:0]) open[k] = 0;
	default: ;
	endcase
end
always @(posedge c1) begin w1 <= w[0]; v1 <= v[0]; end
always @(posedge c2) begin w2 <= w1; v2 <= v1; end
always @(posedge c3) begin q <= w2; q_en <= v2; end
endmodule

// the SDRAM module's chip 1 (AS4C32M16SB-6), and that chip 2 is only initialised: data, and every rule between commands
module sat_core_module #(parameter integer DLY = 2900) (
	input clk, cs, ras_n, cas_n, we_n, input [1:0] ba, input [12:0] a, input [15:0] d, output reg [15:0] q, output reg q_en
);
localparam RB = 13;
localparam integer RCD = 18000, RP = 18000, RAS = 42000, RC = 60000, RRD = 12000;
reg [15:0] mem [0:(1<<24)-1]; reg [12:0] row [0:3]; reg open [0:3]; reg [15:0] w [0:3]; reg v [0:3]; integer errors = 0, k, cmds = 0;
time t_act [0:3], t_pre [0:3], t_wr [0:3], t_la = 0, tck = 0, tl = 0; reg [1:0] m1 = 0; reg c1 = 0, c2 = 0, c3 = 0, v1 = 0, v2 = 0; reg [15:0] w1 = 0, w2 = 0; reg set = 0;
task bad(input string s); begin errors = errors + 1; if (errors < 20) $display("FAIL module: %0s, bank %0d, %0t ps", s, ba, $time); end endtask
initial begin q = 0; q_en = 0; for (k = 0; k < 4; k = k + 1) begin open[k] = 0; w[k] = 0; v[k] = 0; t_act[k] = 0; t_pre[k] = 0; t_wr[k] = 0; end end
// every row of the chip: the longest time between two ACTIVEs, by bank; rows never opened are not counted
time la [0:(4<<RB)-1], ag [0:3]; integer ar; initial begin for (ar = 0; ar < (4 << RB); ar = ar + 1) la[ar] = 0; for (ar = 0; ar < 4; ar = ar + 1) ag[ar] = 0; end
task aged(input [1:0] b, input [RB-1:0] r); begin if (la[{b, r}] != 0 && $time - la[{b, r}] > ag[b]) ag[b] = $time - la[{b, r}]; la[{b, r}] = $time; end endtask
task ages(input string s); begin
	for (ar = 0; ar < (4 << RB); ar = ar + 1) if (la[ar] != 0 && $time - la[ar] > ag[ar >> RB]) ag[ar >> RB] = $time - la[ar];
	$display("%0s: the longest time a row was not opened, by bank, us: %0d %0d %0d %0d", s, ag[0] / 1000000, ag[1] / 1000000, ag[2] / 1000000, ag[3] / 1000000);
	for (ar = 0; ar < 4; ar = ar + 1) if (ag[ar] > 64000000000) begin errors = errors + 1; $display("FAIL %0s, bank %0d: a row waits more than 64 ms", s, ar); end
end endtask
always @(clk) c1 <= #(DLY) clk;
always @(c1) c2 <= #(DLY) c1;
always @(c2) c3 <= #(DLY) c2;
always @(posedge clk) begin
	tck = $time - tl; tl = $time; if (tck > 20000) tck = 9300;
	w[0] = w[1]; v[0] = v[1]; w[1] = w[2]; v[1] = v[2]; w[2] = w[3]; v[2] = v[3]; v[3] = 0;
	if (v[1] && a[11]) w[1][7:0] = 8'hEE; if (v[1] && a[12]) w[1][15:8] = 8'hEE;       // DQM is A[12:11], two clocks early
	if ({ras_n, cas_n, we_n} != 3'b111) cmds = cmds + 1;
	if (cs) begin if (set && {ras_n, cas_n, we_n} != 3'b111 && {ras_n, cas_n} != 2'b00 && we_n) bad("chip 2 used"); end
	else case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!set) bad("ACTIVE before the mode"); if (open[ba]) bad("ACTIVE, open"); if ($time < t_pre[ba] + RP - 200) bad("tRP"); if ($time < t_act[ba] + RC && t_act[ba] > 0) bad("tRC");
		if ($time < t_la + RRD && t_la > 0) bad("tRRD");
		if (!open[ba]) begin aged(ba, a); open[ba] = 1; row[ba] = a; t_act[ba] = $time; t_la = $time; end      // else the chip ignores it
	end
	3'b101, 3'b100: begin
		if (!open[ba]) bad("closed"); if ($time < t_act[ba] + RCD) bad("tRCD"); if (a[9]) bad("column 9");
		if (!open[ba]) ; else if (we_n) begin
			w[2] = mem[{ba, row[ba], a[8:0]}]; w[3] = mem[{ba, row[ba], a[8:0] ^ 9'd1}]; v[2] = 1; v[3] = 1;
			if (a[10]) begin open[ba] = 0; t_pre[ba] = $time + 2 * tck; end
		end else begin
			if (v[0] || v[1] || v[2]) bad("WRITE under read data");
			if (!a[11]) mem[{ba, row[ba], a[8:0]}][7:0] = d[7:0]; if (!a[12]) mem[{ba, row[ba], a[8:0]}][15:8] = d[15:8]; t_wr[ba] = $time;
			if (a[10]) begin open[ba] = 0; t_pre[ba] = $time + 15000; end
		end
		if (a[10] && !open[ba] && t_pre[ba] > $time && t_pre[ba] < t_act[ba] + RAS) bad("tRAS");
	end
	3'b010: for (k = 0; k < 4; k = k + 1) if (a[10] || ba == k[1:0]) begin
		if (open[k] && ($time < t_act[k] + RAS || $time < t_wr[k] + 2 * tck - 200)) bad("PRECHARGE early"); open[k] = 0; t_pre[k] = $time;
	end
	3'b000: begin set = 1; if (a != 13'h0231 || ba != 0) bad("mode"); end
	default: ;
	endcase
end
always @(posedge c1) begin w1 <= w[0]; v1 <= v[0]; end
always @(posedge c2) begin w2 <= w1; v2 <= v1; end
always @(posedge c3) begin q <= w2; q_en <= v2; end
endmodule

module sat_core_tb;
parameter integer MS = 400;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst_br = 1, RESET = 1; initial begin #500000 rst_br = 0; #25000000 RESET = 0; end
wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nCAS, nRAS, nWE, SCLK;
wire clk1, clk2, m1_b, m2_b, m1_v, m2_v, m1_rd, m2_rd, m1_we, m2_we; wire [28:0] m1_a, m2_a; wire [7:0] m1_n, m2_n, m1_e, m2_e; wire [63:0] m1_q, m2_q, m1_d, m2_d;
`ifdef MISTER_DUAL_SDRAM
wire [15:0] MDQ, mq; wire [12:0] MA; wire [1:0] MBA; wire MnCS, MnCAS, MnRAS, MnWE, MCLK, me;
sat_core_module mod(.clk(MCLK), .cs(MnCS), .ras_n(MnRAS), .cas_n(MnCAS), .we_n(MnWE), .ba(MBA), .a(MA), .d(MDQ), .q(mq), .q_en(me));
// a bus nobody drives keeps its last word
reg [15:0] keep = 0; always @(posedge MCLK) keep <= MDQ;
assign MDQ = me ? mq : emu.sdram2.dq_oe ? 16'hzzzz : keep;
`define M2RDS mod.cmds
`define M2WRS 0
`define MODERR mod.errors
`else
`define M2RDS m2.rds
`define M2WRS m2.wrs
`define MODERR 0
`endif
wire hs, vs, de; wire [15:0] al, ar;
emu emu(.CLK_50M(clk50), .PLL_REFCLK(clk50), .PLL_REFRST(rst_br), .RESET(RESET), .HPS_BUS(), .CLK_AUDIO(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080),
	.VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar), .SD_MISO(1'b0), .SD_CD(1'b0), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .USER_IN(7'h7F), .OSD_STATUS(1'b0),
	.DDRAM_CLK(clk1), .DDRAM_BUSY(m1_b), .DDRAM_BURSTCNT(m1_n), .DDRAM_ADDR(m1_a), .DDRAM_DOUT(m1_q), .DDRAM_DOUT_READY(m1_v), .DDRAM_RD(m1_rd), .DDRAM_DIN(m1_d), .DDRAM_BE(m1_e), .DDRAM_WE(m1_we),
`ifdef MISTER_DUAL_SDRAM
	.SDRAM2_EN(1'b1), .SDRAM2_CLK(MCLK), .SDRAM2_A(MA), .SDRAM2_BA(MBA), .SDRAM2_DQ(MDQ), .SDRAM2_nCS(MnCS), .SDRAM2_nCAS(MnCAS), .SDRAM2_nRAS(MnRAS), .SDRAM2_nWE(MnWE),
`else
	.DDRAM2_CLK(clk2), .DDRAM2_BUSY(m2_b), .DDRAM2_BURSTCNT(m2_n), .DDRAM2_ADDR(m2_a), .DDRAM2_DOUT(m2_q), .DDRAM2_DOUT_READY(m2_v), .DDRAM2_RD(m2_rd), .DDRAM2_DIN(m2_d), .DDRAM2_BE(m2_e), .DDRAM2_WE(m2_we),
`endif
	.SDRAM_CLK(SCLK), .SDRAM_CKE(), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE));
sat_core_mem #(.LAT(420000)) m1(.clk(clk1), .ad(m1_a), .bl(m1_n), .rd(m1_rd), .we(m1_we), .di(m1_d), .be(m1_e), .busy(m1_b), .q(m1_q), .v(m1_v));
`ifndef MISTER_DUAL_SDRAM
sat_core_mem #(.LAT(232000)) m2(.clk(clk2), .ad(m2_a), .bl(m2_n), .rd(m2_rd), .we(m2_we), .di(m2_d), .be(m2_e), .busy(m2_b), .q(m2_q), .v(m2_v));
`endif
wire [15:0] q0, q1; wire e0, e1;
sat_core_chip #(.CHIP(0)) c0(.clk(SCLK), .cs(nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(BA), .a(A), .dqm({DQMH, DQML}), .d(DQ), .q(q0), .q_en(e0));
sat_core_chip #(.CHIP(1)) c1(.clk(SCLK), .cs(nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(BA), .a(A), .dqm({DQMH, DQML}), .d(DQ), .q(q1), .q_en(e1));
assign DQ = e0 ? q0 : 16'hzzzz; assign DQ = e1 ? q1 : 16'hzzzz;

// the program's reports: 16-bit writes to RAM-L from 0x002FF000
reg sys0 = 0; always @(posedge clk50) if (!emu.saturn.SYSRES_N && !sys0) begin sys0 <= 1; $display("the SMPC resets the machine, %0d us", $time / 1000000); end
integer good = 0, bad = 0, ends = 0, idx; reg wold = 0; wire wnow = |emu.ddram.raml_wr & emu.ddram.raml_addr[21:1] >= 21'h17F800;
wire [15:0] rep = emu.ddram.raml_din;
always @(posedge emu.clk_ram) begin
	wold <= wnow;
	if (wnow & ~wold) begin
		if (rep[15:8] == 8'hC0) good = good + 1; else if (rep == 16'hD00E) ends = 1; else bad = bad + 1;
		$display("%0s test %0d of the %0s round, %0d us, rate %b", rep[15:8] == 8'hC0 ? "good" : rep == 16'hD00E ? "END" : "FAIL", rep[5:0], rep[6] || rep == 16'hD00E ? "second" : "first", $time / 1000000, emu.clk_rate);
		vram_check; if (want_good != 32 && rep[15:8] == 8'hC0) still_check;
	end
end
// every word written into VDP2's VRAM, as VDP2 takes it off the bus, against the chip once the test is over.
reg [15:0] xv [0:262143]; time xt [0:262143]; reg [1:0] xb [0:262143]; integer xi, xn; reg [17:0] xa; initial for (xi = 0; xi < 262144; xi = xi + 1) xb[xi] = 0;
wire xw = emu.saturn.VDP2.VRAM_REQ & ~emu.saturn.VDP2.WE_N & ~emu.saturn.VDP2.DTEN_N;
always @(posedge emu.clk_sys) if (xw) begin
	xa = emu.saturn.VDP2.A[18:1]; xt[xa] = $time;
	if (!emu.saturn.VDP2.DQM[0]) begin xv[xa][7:0] = emu.saturn.VDP2.DI[7:0]; xb[xa][0] = 1; end
	if (!emu.saturn.VDP2.DQM[1]) begin xv[xa][15:8] = emu.saturn.VDP2.DI[15:8]; xb[xa][1] = 1; end
end
// a word that differs is watched: VDP2 may keep a write until the picture leaves a slot. It is lost if it is not there after 1 ms
integer wn = 0, wlate = 0, wk; reg [17:0] wa [0:255]; time ws [0:255], wmax = 0;
task vram_check; begin
	for (xi = 0; xi < 262144; xi = xi + 1) if (vbad(xi) && wn < 256) begin wa[wn] = xi; ws[wn] = xt[xi]; wn = wn + 1; end
end endtask
function vbad(input integer x); vbad = (xb[x][0] && c0.mem[x][7:0] !== xv[x][7:0]) || (xb[x][1] && c0.mem[x][15:8] !== xv[x][15:8]); endfunction
always #1000000 begin
	xn = 0;
	for (wk = 0; wk < wn; wk = wk + 1) begin
		if (!vbad(wa[wk]) || xt[wa[wk]] != ws[wk]) begin
			if (xt[wa[wk]] == ws[wk]) begin wlate = wlate + 1; if ($time - ws[wk] > wmax) wmax = $time - ws[wk]; end
		end else if ($time - ws[wk] > 1000000000) begin
			bad = bad + 1; $display("FAIL VDP2 VRAM %05x: %04x, not %04x, written at %0t", wa[wk] * 2, c0.mem[wa[wk]], xv[wa[wk]], ws[wk]);
		end else begin wa[xn] = wa[wk]; ws[xn] = ws[wk]; xn = xn + 1; end
	end
	wn = xn;
end
final $display("VDP2 VRAM: %0d words were still on their way at a check and came, at most %0d us after the bus; %0d not settled", wlate, wmax / 1000000, wn);
// the line's length in ps, by the machine's own sync
time hl = 0, hp = 0; reg hso = 0; integer lines = 0;
always @(posedge emu.clk_sys) begin hso <= hs; if (hs & ~hso) begin hp = $time - hl; hl = $time; lines = lines + 1; end end
reg rel = 0; always @(posedge emu.clk_sys) if (!rel && sys0 && emu.saturn.MSHRES_N) begin rel <= 1; $display("the SMPC lets the main CPU go, %0d us", $time / 1000000); end
`ifdef MISTER_DUAL_SDRAM
// the least clk_ram between two requests for work RAM-H: from a read, a write or a refresh to a read, a write or a refresh
integer hist [0:63], gap [0:8], lastk = -1, kk2, since = 0, nk [0:2]; reg [2:0] rq0 = 0, rq1 = 0; integer kd;
initial for (kd = 0; kd < 9; kd = kd + 1) begin gap[kd] = 999; nk[kd % 3] = 0; end
initial for (int m = 0; m < 64; m = m + 1) hist[m] = 0;
always @(posedge emu.clk_ram) begin
	rq1 = {emu.sdram2.rfs, |emu.ramh_wr, emu.sdram2.rd}; since = since + 1;
	if (|(rq1 & ~rq0)) begin
		kk2 = (rq1[0] & ~rq0[0]) ? 0 : (rq1[1] & ~rq0[1]) ? 1 : 2; nk[kk2] = nk[kk2] + 1; if (kk2 == 1) since = since - 1;
		if (lastk >= 0 && since < gap[lastk * 3 + kk2]) begin gap[lastk * 3 + kk2] = since; end
		if (lastk == 1 && since < 64) begin if (kk2 == 0) hist[since / 4] = hist[since / 4] + 1; else hist[16 * kk2 + since / 4] = hist[16 * kk2 + since / 4] + 1; end
		lastk = kk2; since = kk2 == 1;                  // ramh_wr is a clock behind the machine's write: here, and off again below
	end
	rq0 = rq1;
end
final for (int m = 0; m < 48; m = m + 1) if (hist[m] != 0) $display("work RAM-H, a write and then a %0s after %0d clocks: %0d", m < 16 ? "read" : m < 32 ? "write" : "refresh", 4 * (m % 16), hist[m]);   // to 3 more
// upstream's controller never makes a read wait for its bank: one that waits here is slower than on a DE10
// no refresh of RAM-H may wait longer than 6400 clocks: 1024 rows are 61.4 ms then at 106.75 MHz. A read may wait for a refresh
// that had to come (rf_must), not for any other
integer rgap = 0, rgmax = 0, nmust = 0, ndue = 0, nmw = 0, smust = 99; reg fh = 0;
wire rgo = emu.sdram2.hf_go & ~emu.sdram2.hr_e, rmust = rgo & ~emu.sdram2.rf_q & ~(emu.sdram2.rf_due & emu.sdram2.h_ar);
always @(posedge emu.clk_ram) begin
	smust <= rmust ? 0 : smust + (smust < 99); if (rmust) nmust <= nmust + 1; if (rgo & ~emu.sdram2.rf_q & ~rmust) ndue <= ndue + 1;
	if (emu.sdram2.rd_line & ~emu.sdram2.hr_e & smust < 8) begin fh <= 1; nmw <= nmw + 1; end else if (fh & ~emu.sdram2.hold & ~emu.sdr2_busy) fh <= 0;
	if (!emu.sdram2.ready | emu.clk_quiet) rgap <= 0; else if (rgo) begin rgap <= 0; if (rgap > rgmax) rgmax <= rgap; end else rgap <= rgap + 1;
	if (rgap == 6400) begin bad = bad + 1; $display("FAIL work RAM-H waits too long for a refresh, %0t", $time); end;
end
integer nhold = 0; always @(posedge emu.clk_ram) if (emu.sdram2.hold_go && !fh) begin
	nhold = nhold + 1; bad = bad + 1; if (nhold <= 10) $display("FAIL a read of work RAM-H waits for its bank, %0t", $time);
end
final $display("work RAM-H, least clocks from read, write, refresh to read, write, refresh: %0d %0d %0d | %0d %0d %0d | %0d %0d %0d; %0d reads %0d writes %0d refreshes",
	gap[0], gap[1], gap[2], gap[3], gap[4], gap[5], gap[6], gap[7], gap[8], nk[0], nk[1], nk[2]);
`endif
`ifdef MISTER_DUAL_SDRAM
// the refresh of work RAM-H: 1024 rows in a round
time rnd = 0, rmax = 0; integer nrf = 0; reg r9 = 0;
always @(posedge emu.clk_ram) begin
	if (emu.sdram2.hf_go && !emu.sdram2.hr_e) nrf = nrf + 1;
	r9 <= emu.sdram2.h_row[9]; if (r9 & ~emu.sdram2.h_row[9]) begin if (rnd > 0 && $time - rnd > rmax) rmax = $time - rnd; rnd = $time; end
	if (rnd > 0 && $time - rnd > 64000000000 && rmax < 64000000000) begin rmax = 64000000000; bad = bad + 1; $display("FAIL a round of work RAM-H's refresh takes more than 64 ms"); end
end
final $display("work RAM-H: %0d rows refreshed, the longest round of all 1024 %0d us; the longest gap %0d clocks, %0d behind a read, %0d that had to come, %0d reads waited for one",
	nrf, rmax / 1000000, rgmax, ndue, nmust, nmw);
// a half on its way (sdr2_late) may be taken by the bus controllers' DAT_BUF only
integer nl = 0;
always @(posedge emu.clk_sys) if (emu.saturn.SYSRES_N) begin
	if (emu.sdr2_late && !emu.RAMH_CS_N && !emu.MEM_RD_N && emu.sdram2.st_num == 4'd9) begin
		if (emu.saturn.MSH.bsc.DAT_LATE == 0 && emu.SYS_CE_F) nl = nl + 1;
		if (!emu.saturn.MSHRD_N && emu.saturn.MSHWAIT_N) begin bad = bad + 1; $display("FAIL the open bus takes half a word, %0t", $time); end
		if (emu.SYS_CE_R && emu.saturn.SCU.ECWAIT_N_FF) begin bad = bad + 1; $display("FAIL the SCU takes half a word, %0t", $time); end
	end
end
final $display("work RAM-H: %0d edges on which upstream's bypass gives the word", nl);
`endif
// every read of work RAM on the bus, by a CPU or the SCU, against the writes on that bus; and at the end the memory itself
reg [31:0] hsm [0:262143]; reg [3:0] hb [0:262143]; reg [15:0] lsm [0:524287]; reg [1:0] lb [0:524287];
reg hwo = 0, lwo = 0, ck = 0, ckl = 0; reg [17:0] ha, sa; reg [18:0] la; reg [31:0] di, want, got; reg [3:0] wb; integer xk, rbad = 0, nh = 0, ns = 0, nr = 0, nw = 0, nlw = 0;
initial for (xk = 0; xk < 524288; xk = xk + 1) begin lb[xk] = 0; if (xk < 262144) hb[xk] = 0; end
function bit differs(input [31:0] a, input [31:0] b, input [3:0] e); differs = |((a ^ b) & {{8{e[3]}}, {8{e[2]}}, {8{e[1]}}, {8{e[0]}}}); endfunction
task wrong(input string s, input [24:0] a, input [31:0] g, input [31:0] w); begin rbad = rbad + 1; if (rbad <= 40) $display("FAIL %0s at %07x: %08x, not %08x, %0t ps", s, a, g, w, $time); end endtask
always @(posedge emu.clk_ram) begin
	hwo <= |emu.ramh_wr; lwo <= |emu.ddram.raml_wr;
	if (|emu.ramh_wr & ~hwo) begin nw = nw + 1; for (xk = 0; xk < 4; xk = xk + 1) if (emu.ramh_wr[xk]) begin hsm[emu.MEM_A[19:2]][8*xk +: 8] = emu.ramh_din[8*xk +: 8]; hb[emu.MEM_A[19:2]][xk] = 1; end end
	if (|emu.ddram.raml_wr & ~lwo & ~emu.RAML_CS_N) begin nlw = nlw + 1; for (xk = 0; xk < 2; xk = xk + 1) if (emu.ddram.raml_wr[xk]) begin lsm[emu.MEM_A[19:1]][8*xk +: 8] = emu.ddram.raml_din[8*xk +: 8]; lb[emu.MEM_A[19:1]][xk] = 1; end end
end
reg ll2 = 0; wire m_on = ~emu.saturn.MSH.BUS_RLS, s_on = ~emu.saturn.SSH.BUS_RLS;
wire trd = (m_on & emu.saturn.MSH.bsc.BUS_STATE == 4'd7) | (s_on & ~m_on & emu.saturn.SSH.bsc.BUS_STATE == 4'd7);
wire tt2 = (m_on & emu.saturn.MSH.bsc.BUS_STATE == 4'd2) | (s_on & ~m_on & emu.saturn.SSH.bsc.BUS_STATE == 4'd2);
always @(posedge emu.clk_sys) begin
`ifdef MISTER_DUAL_SDRAM
	if (ck) begin got = {di[31:16], ll2 ? emu.sdr2_lq : di[15:0]}; if (differs(got, want, wb)) wrong("a CPU reads work RAM-H", {5'd0, ha, 2'b00}, got, want); end
	ll2 = emu.sdr2_late;
`else
	if (ck && differs(di, want, wb)) wrong("a CPU reads work RAM-H", {5'd0, ha, 2'b00}, di, want);
`endif
	ck = emu.SYS_CE_F & trd & ~emu.RAMH_CS_N; ha = emu.MEM_A[19:2]; di = emu.MEM_DI; want = hsm[ha]; wb = hb[ha]; nh = nh + ck;
	if (emu.SYS_CE_F & tt2 & ~emu.RAML_CS_N & ~emu.MEM_RD_N) begin nr = nr + 1; la = emu.MEM_A[19:1]; if (differs(emu.MEM_DI, lsm[la], {2'b00, lb[la]})) wrong("a CPU reads work RAM-L", {5'd0, la, 1'b0}, emu.MEM_DI, lsm[la]); end
	if (emu.saturn.SCU.CCACHE_WREN) begin ns = ns + 1; sa = emu.saturn.SCU.CBUS_A[19:2]; if (differs(emu.saturn.SCU.ECDI, hsm[sa], hb[sa])) wrong("the SCU reads work RAM-H", {5'd0, sa, 2'b00}, emu.saturn.SCU.ECDI, hsm[sa]); end
end

task ram_check; begin
`ifdef MISTER_DUAL_SDRAM
	for (xk = 0; xk < 262144; xk = xk + 1) begin
		sa = xk; got = {mod.mem[{1'b0, sa[17], 4'd0, sa[16:8], sa[7:0], 1'b0}], mod.mem[{1'b0, sa[17], 4'd0, sa[16:8], sa[7:0], 1'b1}]};
		if (differs(got, hsm[xk], hb[xk])) wrong("work RAM-H holds", {5'd0, sa, 2'b00}, got, hsm[xk]);
	end
`endif
	$display("bus checks: RAM-H %0d reads by the CPUs, %0d by the SCU, %0d writes; RAM-L %0d reads %0d writes; VDP2 %0d writes by the CPUs, %0d words on their way; %0d wrong", nh, ns, nw, nr, nlw, ncw, cwp - crp, rbad);
	if (rbad) bad = bad + 1;
end endtask
// a CPU's write to VDP2, as the bus controller ends it, against what the SCU's two-entry buffer gives VDP2, in order
reg [35:0] cq [0:255]; reg [17:0] cx; integer cwp = 0, crp = 0, ncw = 0; reg [2:0] cwe;
wire cwr = emu.SYS_CE_F & tt2 & ~emu.saturn.MSHCS2_N & ~&emu.saturn.MSHDQM_N & emu.saturn.CA[24:19] == 6'b111100;
wire [15:0] cdq = emu.saturn.VDP2.DI; wire csg = xw & ~emu.saturn.VDP2.BURST;
always @(posedge emu.clk_sys) begin
	if (cwr) begin
		ncw = ncw + 1; cx = emu.saturn.CA[18:1];
		if (~&emu.saturn.MSHDQM_N[3:2]) begin cq[cwp & 255] = {cx & ~18'd1, emu.saturn.MSHDQM_N[3:2], emu.saturn.MSHDO[31:16]}; cwp = cwp + 1; end
		if (~&emu.saturn.MSHDQM_N[1:0]) begin cq[cwp & 255] = {cx | 18'd1, emu.saturn.MSHDQM_N[1:0], emu.saturn.MSHDO[15:0]}; cwp = cwp + 1; end
	end
	if (csg) begin
		if (crp == cwp) wrong("VDP2 gets a write no CPU made", {6'h3C, emu.saturn.VDP2.A[18:1], 1'b0}, cdq, 0);
		else begin
			if (cq[crp & 255][35:18] !== emu.saturn.VDP2.A[18:1] || cq[crp & 255][17:16] !== emu.saturn.VDP2.DQM ||
			    (~cq[crp & 255][16] && cq[crp & 255][7:0] !== cdq[7:0]) || (~cq[crp & 255][17] && cq[crp & 255][15:8] !== cdq[15:8]))
				begin wrong("a CPU's write to VDP2", {6'h3C, emu.saturn.VDP2.A[18:1], 1'b0}, cdq, cq[crp & 255][15:0]); crp = cwp - 1; end
			crp = crp + 1;
		end
	end
end
// sat_core_mix.py's copies of what nobody else touches: destination, whether its source is work RAM-L
integer st_i, st_k, st_n; reg [24:0] sd; reg [31:0] sw;
function [31:0] at(input [24:0] a);
	at = a[24:21] == 4'b0001 ? {lsm[a[19:1]], lsm[a[19:1] | 19'd1]} : a[24:20] == 5'h1E ? {c0.mem[a[18:1]], c0.mem[a[18:1] | 18'd1]} : hsm[a[19:2]];
endfunction
task still_check; begin
	for (st_i = 0; st_i < 8; st_i = st_i + 1) begin
		case (st_i) 0: sd = 25'h00B0000; 1: sd = 25'h1E60000; 2: sd = 25'h00B1000; 3: sd = 25'h1E61000; 4: sd = 25'h0230000; 5: sd = 25'h1E62000; 6: sd = 25'h1E64000; default: sd = 25'h1E63000; endcase
		st_n = 0;
		for (st_k = 0; st_k < 256; st_k = st_k + 1) begin
			sw = st_i == 2 || st_i == 3 || st_i == 6 ? at(25'h0220000 + st_k * 4) : hsm[18'h28000 + st_k];
			got = st_i == 0 || st_i == 2 ? hsm[sd[19:2] + st_k] : at(sd + st_k * 4);
			if (got !== sw) begin st_n = st_n + 1; if (st_n <= 6) $display("  copy %0d, longword %0d: %08x, not %08x", st_i, st_k, got, sw); end
		end
		if (st_n) begin bad = bad + 1; $display("FAIL copy %0d (0 to 6 the DMAC, 7 the SCU): %0d of 256 longwords", st_i, st_n); end
	end
end endtask
// sat_core_mix.py does not wait for the SMPC's firmware: the resets are the bench's, and its NMIs at a change of the clock are kept off
initial if ($test$plusargs("GOOD")) begin
	force emu.saturn.MSHNMI_N = 1; force emu.saturn.SSHNMI_N = 1;
	force emu.saturn.SYSRES_N = 0; force emu.saturn.MSHRES_N = 0; force emu.saturn.SSHRES_N = 0; #2000000000;
	force emu.saturn.SYSRES_N = 1; #100000000; force emu.saturn.MSHRES_N = 1; force emu.saturn.SSHRES_N = 1;
end
integer ms, most = MS, want_good = 32; initial begin void'($value$plusargs("GOOD=%d", want_good)); void'($value$plusargs("MS=%d", most)); end
initial begin
	for (ms = 0; ms < most && !ends; ms = ms + 1) begin #1000000000; $fflush; if (want_good != 32 && ms % 2 == 1) $display("%0d ms: PC %08x %08x, DSTA %08x, SCU states %0d %0d %0d", ms + 1, emu.saturn.MSH.core.PC, emu.saturn.SSH.core.PC, emu.saturn.SCU.DSTA, emu.saturn.SCU.CBUS_ST, emu.saturn.SCU.BBUS_ST, emu.saturn.SCU.DMA_ST); if (ms % 20 == 19) $display("%0d ms: %0d lines, line %0d ps, rate %b, DDR2 reads %0d writes %0d", ms + 1, lines, hp, emu.clk_rate, `M2RDS, `M2WRS); end
	$display("line %0d ps, rate %b", hp, emu.clk_rate);
	#20000000 ram_check; vram_check; #1100000000;
	c0.ages("video RAM"); c1.ages("sound RAM");
`ifdef MISTER_DUAL_SDRAM
	mod.ages("module");
`endif
	if (ends == 1 && bad == 0 && good == want_good && c0.errors + c1.errors + `MODERR == 0 && (emu.clk_rate == 2'd1 || want_good != 32)) $display("PASS sat_core: %0d reports", good);
	else $display("FAIL sat_core: good %0d bad %0d end %0d, chip errors %0d", good, bad, ends, c0.errors + c1.errors + `MODERR);
	$finish;
end
endmodule
