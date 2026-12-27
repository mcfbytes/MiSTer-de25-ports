// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/trs80_save.sh. A slot is 6278 words of 64 bits: the mark and a count, one unused, four of registers, 128 of screen
// (3C00-3FFF), 6144 of memory (4000-FFFF). The CPU runs between the load and the save, so the memory holds only opcodes that
// write no memory and do not jump (40-6F, 78-BF), and the registers are not compared.
`timescale 1ns/1ps
module tb;
reg clk = 0;
always #11.743 clk = ~clk;
integer      errors = 0, i, n, stall = 0;
reg          reset = 1, load = 0, save = 0, valid = 0;
reg    [1:0] slot = 0;
reg   [63:0] mem [0:32767];
wire         stalled = stall != 0;
wire  [28:0] addr;
wire  [63:0] din;
reg   [63:0] dout = 0;
wire         rd, we;
integer      late = 0;
reg   [14:0] from;
trs80 u(.reset(reset), .clk42m(clk), .omikron(1'b0), .omkr_data(8'd0), .reset_mapper(1'b0), .skin(1'b0), .joy0(8'd0), .joy1(8'd0), .joytype(2'd0),
	.ps2_key(11'd0), .kybdlayout(1'b0), .disp_color(2'd0), .lcasetype(1'b0), .overscan(2'd0), .overclock(2'd0), .flicker(1'b0), .debug(1'b0),
	.dn_clk(clk), .dn_go(1'b0), .dn_wr(1'b0), .dn_rd(1'b0), .dn_addr(17'd0), .dn_data(8'd0), .loader_download(1'b0), .execute_addr(16'd0),
	.execute_enable(1'b0), .execute_method(2'd0), .debug_select_line(1'b0), .dbg_max_addr(16'd0), .dbg_min_addr(16'd0), .img_mounted(4'd0),
	.img_readonly(4'd0), .img_size(32'd0), .sd_ack(1'b0), .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_dout_strobe(1'b0), .UART_RXD(1'b1),
	.UART_CTS(1'b0), .UART_DSR(1'b0), .uart_mode(8'd0), .uart_speed(32'd9600), .DDRAM_BUSY(stalled), .DDRAM_ADDR(addr), .DDRAM_DOUT(dout),
	.DDRAM_DOUT_READY(valid), .DDRAM_RD(rd), .DDRAM_DIN(din), .DDRAM_WE(we), .load_state(load), .save_state(save), .ss_slot(slot));
// the port: a command counts on a clock with BUSY low; read data comes 20 to 60 clocks later, whatever BUSY does then
always @(posedge clk) begin
	valid <= 0;
	if (stall != 0) stall <= stall - 1;
	else if (rd || we) begin
		if (addr[28:15] !== 14'h0F80) begin errors = errors + 1; $display("FAIL an access at %h", addr); end
		if (we) mem[addr[14:0]] <= din;
		else begin from <= addr[14:0]; late <= 20 + $urandom % 40; end
		stall <= ($urandom % 40 == 0) ? 213 : $urandom % 24;
	end
	if (late > 1) late <= late - 1;
	if (late == 1) begin dout <= mem[from]; valid <= 1; late <= 0; end
end
function [7:0] op(input integer r);
	op = (r & 1) ? 8'h40 + 8'((r >> 1) % 48) : 8'h78 + 8'((r >> 1) % 72);
endfunction
task press(input l, input s, input [1:0] where);
	begin
		slot = where; @(negedge clk); load = l; save = s;
		repeat (20) @(negedge clk);
		load = 0; save = 0;
	end
endtask
initial begin
	for (i = 0; i < 32768; i = i + 1) mem[i] = 0;
	for (i = 6; i < 6278; i = i + 1) for (n = 0; n < 8; n = n + 1) mem[i][8*n +: 8] = op($urandom);
	mem[0] = 64'h0000310A_00000001;
	repeat (200) @(negedge clk);
	reset = 0;
	repeat (20000) @(negedge clk);
	press(1, 0, 0);
	repeat (900000) @(negedge clk);
	press(0, 1, 1);
	repeat (900000) @(negedge clk);
	if (mem[8192] !== 64'h0000310A_00000001) begin errors = errors + 1; $display("FAIL the mark of slot 1 is %h", mem[8192]); end
	for (i = 6; i < 6278; i = i + 1) if (mem[8192 + i] !== mem[i]) begin
		errors = errors + 1;
		if (errors < 9) $display("FAIL word %0d: %h, wanted %h", i, mem[8192 + i], mem[i]);
	end
	$display("END save, %0d errors", errors);
	$finish;
end
endmodule
