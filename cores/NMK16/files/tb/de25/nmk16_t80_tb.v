// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/third_party_gen/t80/T80s.v driven by the same file of pins as nmk16_t80_tb.vhd, the outputs written after every clock.
`timescale 1ns/1ps
module tb;
reg clk = 0; reg [15:0] p = 0; reg [7:0] rom [0:255];
wire [15:0] a; wire [7:0] d, q;
wire [7:0] di = p[15] ? (^a === 1'bx ? 8'h00 : rom[a[7:0]]) : p[7:0];
T80s u (.RESET_n(p[14]), .CLK(clk), .CEN(p[13]), .WAIT_n(p[12]), .INT_n(p[11]), .NMI_n(p[10]), .BUSRQ_n(p[9]), .OUT0(p[8]), .DI(di), .A(a), .DO(d),
	.M1_n(q[7]), .MREQ_n(q[6]), .IORQ_n(q[5]), .RD_n(q[4]), .WR_n(q[3]), .RFSH_n(q[2]), .HALT_n(q[1]), .BUSAK_n(q[0]));
integer fi, fo; reg [15:0] s;
initial begin
	$readmemb("stim.txt.rom", rom); fi = $fopen("stim.txt", "r"); fo = $fopen("verilog.txt", "w");
	while ($fscanf(fi, "%b\n", s) == 1) begin
		p = s; #5 clk = 1; #4 $fdisplay(fo, "%b %b %b", a, d, q); #1 clk = 0; #5;
	end
	$fclose(fo); $finish;
end
endmodule
