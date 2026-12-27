// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of the keyboard path (tb/de25/apple1_ps2.sh): scan codes into ps2_device, characters out of ps2keyboard.
`timescale 1ns/1ps
module apple1_ps2_tb;
reg clk = 0;
always #20 clk = ~clk;

// hps_io's PS/2 clock (sys/hps_io.sv, "PS2"): it turns every PS2DIV + 1 clocks
reg clk_ps2 = 0;
integer cnt = 0;
always @(posedge clk) begin
	cnt <= cnt + 1;
	if (cnt == `DIV) begin clk_ps2 <= ~clk_ps2; cnt <= 0; end
end

reg  [7:0] wdata = 0;
reg        we = 0, rst = 1;
wire       kclk, kdat, empty;
wire [8:0] rdata;
ps2_device dev(.clk_sys(clk), .wdata(wdata), .we(we), .ps2_clk(clk_ps2), .ps2_clk_out(kclk), .ps2_dat_out(kdat),
	.tx_empty(empty), .ps2_clk_in(1'b1), .ps2_dat_in(1'b1), .rdata(rdata), .rd(1'b0));

reg        address = 1;
wire [7:0] dout;
ps2keyboard dut(.clk25(clk), .rst(rst), .key_clk(kclk), .key_din(kdat), .cs(1'b1), .address(address), .dout(dout));

// the 6502: 25 clocks a bus cycle; the status, then the data once it is ready
reg [6:0] got [0:1023];
integer phase = 0, n_got = 0;
always @(negedge clk) begin
	if (phase == 24) begin
		phase <= 0;
		if (!rst && !address) begin got[n_got] <= dout[6:0]; n_got <= n_got + 1; end
		address <= !(!rst && address && dout[7]);
	end
	else phase <= phase + 1;
end

// scan code, plain, shifted: the core's own table, "4" for the plain backslash included (de25/NOTES.md, "Upstream's")
localparam NK = 50;
reg [23:0] keys [0:NK-1];
initial begin
	keys[ 0] = {8'h1C, "AA"}; keys[ 1] = {8'h32, "BB"}; keys[ 2] = {8'h21, "CC"}; keys[ 3] = {8'h23, "DD"};
	keys[ 4] = {8'h24, "EE"}; keys[ 5] = {8'h2B, "FF"}; keys[ 6] = {8'h34, "GG"}; keys[ 7] = {8'h33, "HH"};
	keys[ 8] = {8'h43, "II"}; keys[ 9] = {8'h3B, "JJ"}; keys[10] = {8'h42, "KK"}; keys[11] = {8'h4B, "LL"};
	keys[12] = {8'h3A, "MM"}; keys[13] = {8'h31, "NN"}; keys[14] = {8'h44, "OO"}; keys[15] = {8'h4D, "PP"};
	keys[16] = {8'h15, "QQ"}; keys[17] = {8'h2D, "RR"}; keys[18] = {8'h1B, "SS"}; keys[19] = {8'h2C, "TT"};
	keys[20] = {8'h3C, "UU"}; keys[21] = {8'h2A, "VV"}; keys[22] = {8'h1D, "WW"}; keys[23] = {8'h22, "XX"};
	keys[24] = {8'h35, "YY"}; keys[25] = {8'h1A, "ZZ"}; keys[26] = {8'h45, "0)"}; keys[27] = {8'h16, "1!"};
	keys[28] = {8'h1E, "2@"}; keys[29] = {8'h26, "3#"}; keys[30] = {8'h25, "4$"}; keys[31] = {8'h2E, "5%"};
	keys[32] = {8'h36, "6^"}; keys[33] = {8'h3D, "7&"}; keys[34] = {8'h3E, "8*"}; keys[35] = {8'h46, "9("};
	keys[36] = {8'h4E, "-_"}; keys[37] = {8'h55, "=+"}; keys[38] = {8'h5D, "4|"}; keys[39] = {8'h66, 16'h0808};
	keys[40] = {8'h29, "  "}; keys[41] = {8'h5A, 16'h0D0D}; keys[42] = {8'h54, "[{"}; keys[43] = {8'h5B, "]}"};
	keys[44] = {8'h4C, ";:"}; keys[45] = {8'h52, 8'h27, 8'h22}; keys[46] = {8'h41, ",<"}; keys[47] = {8'h49, ".>"};
	keys[48] = {8'h4A, "/?"}; keys[49] = {8'h1C, "AA"};
end

reg [6:0] want [0:1023];
integer n_want = 0;
task send(input [7:0] b);
	@(negedge clk); wdata = b; we = 1;
	@(negedge clk); we = 0;
	repeat (3) @(negedge clk);
	while (!empty) @(negedge clk);
endtask

integer i, bad = 0;
initial begin
	repeat (100) @(negedge clk); rst = 0;
`ifdef FEW
	for (i = 26; i < 29; i = i + 1) begin
`else
	for (i = 0; i < NK; i = i + 1) begin
`endif
		send(keys[i][23:16]); send(8'hF0); send(keys[i][23:16]);
		want[n_want] = keys[i][14:8]; n_want = n_want + 1;
		send(8'h12); send(keys[i][23:16]); send(8'hF0); send(keys[i][23:16]); send(8'hF0); send(8'h12);
		want[n_want] = keys[i][6:0]; n_want = n_want + 1;
		// the up arrow, pressed and released: no character
		send(8'hE0); send(8'h75); send(8'hE0); send(8'hF0); send(8'h75);
	end
	repeat (2000) @(negedge clk);
	if (n_got != n_want) begin bad = bad + 1; $display("BENCH BAD %0d characters read, %0d typed", n_got, n_want); end
	for (i = 0; i < n_want; i = i + 1)
		if (got[i] !== want[i]) begin bad = bad + 1; $display("BENCH BAD character %0d: %02x, not %02x", i, got[i], want[i]); end
	if (bad == 0) $display("BENCH OK %0d characters, PS2DIV %0d", n_got, `DIV);
	$finish;
end
endmodule
