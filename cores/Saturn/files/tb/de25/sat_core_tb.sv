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
reg [15:0] prog [0:4095]; integer i;
localparam [127:0] ST = 128'd2 << 33;     // region USA: 60 Hz
assign status = ST, ioctl_upload = 0, ioctl_rd = 0, sd_ack = 0, img_mounted = 0, buttons = 0, sdram_sz = 16'h8003, RTC = 0, EXT_BUS[35:32] = 0, EXT_BUS[31:16] = 0;
initial begin
	for (i = 0; i < 4096; i = i + 1) prog[i] = 0;
	$readmemh("prog.hex", prog);
	ioctl_download = 0; ioctl_index = 0; ioctl_addr = 0; ioctl_dout = 0; ioctl_wr = 0;
	#30000000; @(posedge clk_sys); ioctl_download <= 1; repeat (20) @(posedge clk_sys);
	for (i = 0; i < 1024; i = i + 1) begin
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
reg [15:0] mem [0:(1<<18)-1]; reg [12:0] row [0:3]; reg open [0:3]; reg [15:0] w [0:3]; reg v [0:3]; integer errors = 0, k;
reg c1 = 0, c2 = 0, c3 = 0, v1 = 0, v2 = 0; reg [15:0] w1 = 0, w2 = 0;
initial begin q = 0; q_en = 0; for (k = 0; k < 4; k = k + 1) begin open[k] = 0; w[k] = 0; v[k] = 0; end end
always @(clk) c1 <= #(DLY) clk;
always @(c1) c2 <= #(DLY) c1;
always @(c2) c3 <= #(DLY) c2;                // 3 x DLY after the edge before the one that takes it: tAC and the round trip
always @(posedge clk) begin
	w[0] = w[1]; v[0] = v[1]; w[1] = w[2]; v[1] = v[2]; w[2] = w[3]; v[2] = v[3]; v[3] = 0;
	if (cs == CHIP[0]) case ({ras_n, cas_n, we_n})
	3'b011: begin if (open[ba]) errors = errors + 1; open[ba] = 1; row[ba] = a; if (a[12:6] != 0) errors = errors + 1; end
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
localparam integer RCD = 18000, RP = 18000, RAS = 42000, RC = 60000, RRD = 12000;
reg [15:0] mem [0:(1<<24)-1]; reg [12:0] row [0:3]; reg open [0:3]; reg [15:0] w [0:3]; reg v [0:3]; integer errors = 0, k, cmds = 0;
time t_act [0:3], t_pre [0:3], t_wr [0:3], t_la = 0, tck = 0, tl = 0; reg [1:0] m1 = 0; reg c1 = 0, c2 = 0, c3 = 0, v1 = 0, v2 = 0; reg [15:0] w1 = 0, w2 = 0; reg set = 0;
task bad(input string s); begin errors = errors + 1; if (errors < 20) $display("FAIL module: %0s, bank %0d, %0t ps", s, ba, $time); end endtask
initial begin q = 0; q_en = 0; for (k = 0; k < 4; k = k + 1) begin open[k] = 0; w[k] = 0; v[k] = 0; t_act[k] = 0; t_pre[k] = 0; t_wr[k] = 0; end end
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
		open[ba] = 1; row[ba] = a; t_act[ba] = $time; t_la = $time;
	end
	3'b101, 3'b100: begin
		if (!open[ba]) bad("closed"); if ($time < t_act[ba] + RCD) bad("tRCD"); if (a[9]) bad("column 9");
		if (we_n) begin
			w[2] = mem[{ba, row[ba], a[8:0]}]; w[3] = mem[{ba, row[ba], a[8:0] ^ 9'd1}]; v[2] = 1; v[3] = 1;
			if (a[10]) begin open[ba] = 0; t_pre[ba] = $time + 2 * tck; end
		end else begin
			if (v[0] || v[1] || v[2]) bad("WRITE under read data");
			if (!a[11]) mem[{ba, row[ba], a[8:0]}][7:0] = d[7:0]; if (!a[12]) mem[{ba, row[ba], a[8:0]}][15:8] = d[15:8]; t_wr[ba] = $time;
			if (a[10]) begin open[ba] = 0; t_pre[ba] = $time + 2 * tck; end
		end
		if (a[10] && t_pre[ba] < t_act[ba] + RAS) bad("tRAS");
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
assign MDQ = me ? mq : 16'hzzzz;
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
	end
end
// the line's length in ps, by the machine's own sync
time hl = 0, hp = 0; reg hso = 0; integer lines = 0;
always @(posedge emu.clk_sys) begin hso <= hs; if (hs & ~hso) begin hp = $time - hl; hl = $time; lines = lines + 1; end end
reg rel = 0; always @(posedge emu.clk_sys) if (!rel && sys0 && emu.saturn.MSHRES_N) begin rel <= 1; $display("the SMPC lets the main CPU go, %0d us", $time / 1000000); end
`ifdef MISTER_DUAL_SDRAM
// the least clk_ram between two requests for work RAM-H: from a read, a write or a refresh to a read, a write or a refresh
integer gap [0:8], lastk = -1, kk2, since = 0, nk [0:2]; reg [2:0] rq0 = 0, rq1 = 0; integer kd;
initial for (kd = 0; kd < 9; kd = kd + 1) begin gap[kd] = 999; nk[kd % 3] = 0; end
always @(posedge emu.clk_ram) begin
	rq1 = {emu.sdram2.rfs, emu.sdram2.wr_pre, emu.sdram2.rd}; since = since + 1;
	if (|(rq1 & ~rq0)) begin
		kk2 = (rq1[0] & ~rq0[0]) ? 0 : (rq1[1] & ~rq0[1]) ? 1 : 2; nk[kk2] = nk[kk2] + 1;
		if (lastk >= 0 && since < gap[lastk * 3 + kk2]) begin gap[lastk * 3 + kk2] = since; end
		lastk = kk2; since = 0;
	end
	rq0 = rq1;
end
final $display("work RAM-H, least clocks from read, write, refresh to read, write, refresh: %0d %0d %0d | %0d %0d %0d | %0d %0d %0d; %0d reads %0d writes %0d refreshes",
	gap[0], gap[1], gap[2], gap[3], gap[4], gap[5], gap[6], gap[7], gap[8], nk[0], nk[1], nk[2]);
`endif
`ifdef MISTER_DUAL_SDRAM
// a half on its way (sdr2_late) may be taken by the bus controllers' DAT_BUF only; and the row compare is the address's
integer nl = 0;
always @(posedge emu.clk_sys) if (emu.saturn.SYSRES_N) begin
	if (emu.sdr2_row_hit !== (emu.MEM_A[19:10] == emu.sdr2_row)) begin bad = bad + 1; $display("FAIL row compare, %0t", $time); end
	if (emu.sdr2_late && !emu.RAMH_CS_N && !emu.MEM_RD_N && emu.sdram2.st_num == 4'd9) begin
		if (emu.saturn.MSH.bsc.DAT_LATE == 0 && emu.SYS_CE_F) nl = nl + 1;
		if (!emu.saturn.MSHRD_N && emu.saturn.MSHWAIT_N) begin bad = bad + 1; $display("FAIL the open bus takes half a word, %0t", $time); end
		if (emu.SYS_CE_R && emu.saturn.SCU.ECWAIT_N_FF) begin bad = bad + 1; $display("FAIL the SCU takes half a word, %0t", $time); end
	end
end
final $display("work RAM-H: %0d edges on which upstream's bypass gives the word", nl);
`endif
integer ms;
initial begin
	for (ms = 0; ms < MS && !ends; ms = ms + 1) begin #1000000000; if (ms % 20 == 19) $display("%0d ms: %0d lines, line %0d ps, rate %b, DDR2 reads %0d writes %0d", ms + 1, lines, hp, emu.clk_rate, `M2RDS, `M2WRS); end
	$display("line %0d ps, rate %b", hp, emu.clk_rate);
	if (ends == 1 && bad == 0 && good == 24 && c0.errors + c1.errors + `MODERR == 0 && emu.clk_rate == 2'd1) $display("PASS sat_core: 24 memory tests, 12 at each clock, 2 of them SCU DMAs");
	else $display("FAIL sat_core: good %0d bad %0d end %0d, chip errors %0d", good, bad, ends, c0.errors + c1.errors + `MODERR);
	$finish;
end
endmodule
