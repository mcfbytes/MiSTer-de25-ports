// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of rtl/apple1.v (tb/de25/apple1_system.sh): one text file, the characters written to the screen, a checksum.
`timescale 1ns/1ps
module apple1_system_tb;
reg clk = 0;
always #20 clk = ~clk;

reg         rst_n = 0, dl = 0;
reg   [7:0] data = 0;
reg  [15:0] addr = 0;
wire        hs, vs, r, g, b, de, tx, cts;
wire [15:0] pc;
apple1 #(
`include "names.vh"
) dut(.clk25(clk), .rst_n(rst_n), .uart_rx(1'b1), .uart_tx(tx), .uart_cts(cts), .ps2_clk(1'b1), .ps2_din(1'b1),
	.ps2_select(1'b1), .vga_h_sync(hs), .vga_v_sync(vs), .vga_red(r), .vga_grn(g), .vga_blu(b), .vga_cls(1'b0),
	.vga_de(de), .ioctl_download(dl), .textinput_dout(data), .textinput_addr(addr), .pc_monitor(pc), .large_ram(1'b0));

// every clock's outputs into one checksum, printed once a frame
reg [63:0] sum = 1;
reg        old_vs = 0;
integer    clocks = 0;
always @(negedge clk) begin
	clocks <= clocks + 1;
	sum <= {sum[62:0], sum[63] ^ sum[62] ^ sum[60] ^ sum[59]} ^ {41'd0, hs, vs, r, g, b, de, tx, pc};
	old_vs <= vs;
	if (old_vs && !vs) $display("BENCH frame %0d %h", clocks, sum);
end

// the characters the 6502 writes to $D012, one CPU enable each; the first is WozMon's set-up of the port
reg [8*256-1:0] scr = 0;
integer n = 0;
reg [3:0] ok = 0;
always @(negedge clk) if (dut.vga_cs && dut.we && dut.cpu_clken && !dut.ab[0]) begin
	n <= n + 1;
	scr <= {scr[8*255-1:0], dut.dbo[6:0] == 7'h0D ? "~" : {1'b0, dut.dbo[6:0]}};
	$display("BENCH char %0d %02x", clocks, dut.dbo);
end

localparam LEN = 7;                              // the last byte of a file is lost (de25/NOTES.md, "Upstream's")
localparam [8*LEN-1:0] TXT = {"E000R", 8'h0A, 8'h0A};
integer i;
initial begin
	repeat (100) @(negedge clk); rst_n = 1;
	repeat (400000) @(negedge clk);              // 16 ms: the backslash is out
	dl = 1;
	for (i = 0; i < LEN; i = i + 1) begin
		data = TXT[8*(LEN-1-i) +: 8]; addr = 16'(i);
		repeat (5) @(negedge clk);
	end
	dl = 0; addr = LEN;
	repeat (3000000) @(negedge clk);             // 120 ms
	$display("BENCH screen %0s", scr);
	// ~ is a return: "\~", the typed line, the address and its byte, then BASIC's prompt
	ok[0] = has("\\~", 0);
	ok[1] = has("E000R~", 1);
	ok[2] = has("E000: 4C", 2);
	ok[3] = scr[7:0] == ">";
	if (&ok)
		$display("BENCH OK %0d characters", n);
	else $display("BENCH BAD the screen's text is not the one expected (%b)", ok);
	$finish;
end

// is TEXT on the screen after everything found before it (NTH says which call it is, 0 starts over)
integer from = 0;
function automatic has(input [8*16-1:0] text, input integer nth);
	integer len, k;
	len = 0;
	for (k = 0; k < 16; k = k + 1) if (text[8*k +: 8] != 0) len = k + 1;
	if (nth == 0) from = 255;
	has = 0;
	for (k = from; k >= len - 1 && !has; k = k - 1)
		if (((scr >> (8 * (k - len + 1))) & ((2048'd1 << (8 * len)) - 1)) == 2048'(text)) begin
			has = 1; from = k - len;
		end
endfunction
endmodule
