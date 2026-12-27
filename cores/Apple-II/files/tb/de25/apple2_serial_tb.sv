// SPDX-License-Identifier: GPL-3.0-or-later
// The Super Serial Card with the levels Apple-II.sv gives it while the framework has no serial lane (tb/de25/apple2_bench.sh
// serial): three bytes at 19200 baud leave in order and the transmitter is free again. With CTS_HIGH it must not be.
`timescale 1ns/1ps
module ssc_rom(input clk, input [10:0] addr, output reg [7:0] data); always @(posedge clk) data <= addr[7:0]; endmodule
module apple2_serial_tb;
reg clk = 0, clk50 = 0, reset = 1;
always #34.921 clk = ~clk;
always #10 clk50 = ~clk50;
`ifdef CTS_HIGH
localparam CTS = 1'b1;
`else
localparam CTS = 1'b0;
`endif
reg [15:0] a = 16'h0; reg rw_n = 1, ds_n = 1; reg [7:0] d = 0; wire [7:0] q; wire txd, irq_n;
superserial dut(.IO_SELECT_N(1'b1), .ADDRESS(a), .RW_N(rw_n), .IO_STROBE_N(1'b1), .IRQ_N(irq_n), .RESET(reset), .CLK_50M(clk50),
	.CLK_14M(clk), .CLK_2M(1'b0), .PH_2(1'b0), .DEVICE_SELECT_N(ds_n), .DATA_IN(d), .DATA_OUT(q), .ROM_EN(),
	.UART_RXD(1'b1), .UART_TXD(txd), .UART_CTS(CTS), .UART_RTS(), .UART_DTR(), .UART_DSR(1'b0));
task bus(input [3:0] r, input w, input [7:0] v);
	begin
		@(posedge clk); #2 a = {12'hC0A, r}; rw_n = ~w; d = v; ds_n = 0;
		repeat (7) @(posedge clk);
		#2 ds_n = 1; rw_n = 1; repeat (7) @(posedge clk);
	end
endtask
localparam real BIT = 51840.0;   // 16 x 6 periods of 50 MHz / 27
reg [7:0] got [0:3]; integer n = 0, k, tries;
always begin
	@(negedge txd);
	if (!reset) begin
		#(BIT * 1.5);
		for (k = 0; k < 8; k = k + 1) begin got[n][k] = txd; #(BIT); end
		if (txd !== 1'b1) $display("FAIL no stop bit");
		n = n + 1;
	end
end
task send(input [7:0] v);
	begin
		tries = 0; a = 16'hC0A9;
		while (q[4] !== 1'b1 && tries < 3000) begin repeat (14) @(posedge clk); tries = tries + 1; end
		if (tries >= 3000) begin $display("FAIL the transmitter is never free (byte %h)", v); $finish; end
		bus(4'h8, 1, v);
	end
endtask
initial begin
	repeat (40) @(posedge clk); #2 reset = 0; repeat (40) @(posedge clk);
	bus(4'hB, 1, 8'h1F); bus(4'hA, 1, 8'h0B);
	send(8'hA5); send(8'h3C); send(8'h81); send(8'h55);
	#(BIT * 24);
	if (n < 3 || got[0] !== 8'hA5 || got[1] !== 8'h3C || got[2] !== 8'h81) $display("FAIL %0d bytes: %h %h %h", n, got[0], got[1], got[2]);
	else $display("PASS %0d bytes", n);
	$finish;
end
endmodule
