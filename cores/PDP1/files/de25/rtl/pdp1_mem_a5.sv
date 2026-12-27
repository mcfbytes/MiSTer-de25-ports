// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pdp1_mem_a5.sv -- src/memory.v for the DE25-Nano (de25/NOTES.md, "Memories")
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// The eight modules of src/memory.v by name and ports, without Cyclone V megafunctions. Every RAM and ROM gives its
// data two clocks after the address, as the DE10's do. tb/de25/pdp1_mem.sh compares them with models of the DE10's.

// FIO-DEC character shapes, from fiodec_charset.mif
module pdp1_terminal_charset (
	input  wire [11:0] address,
	input  wire        clock,
	output reg  [15:0] q
);

wire [15:0] rom_q;
a5_spram_sz #(.addr_width(12), .data_width(16), .numwords(4096), .mem_init_file("fiodec_charset.mif"),
	.mem_name("CHARSET")) rom (.clock(clock), .address(address), .data(16'd0), .enable(1'b1), .wren(1'b0),
	.q(rom_q), .cs(1'b1));

always @(posedge clock) q <= rom_q;

endmodule


// The console's picture, from console_bg.mif: 1024 lines of 40 words (the DE10 declares 45056 and fills 40960)
module console_bg_image (
	input  wire [15:0] address,
	input  wire        clock,
	output reg  [31:0] q
);

wire [31:0] rom_q;
a5_spram_sz #(.addr_width(16), .data_width(32), .numwords(40960), .mem_init_file("console_bg.mif"),
	.mem_name("CONSOLE")) rom (.clock(clock), .address(address), .data(32'd0), .enable(1'b1), .wren(1'b0),
	.q(rom_q), .cs(1'b1));

always @(posedge clock) q <= rom_q;

endmodule


// The next 8 lines of the CRT; a read of the word being written gives the old data, as on the DE10
module pdp1_vga_rowbuffer (
	input  wire        clock,
	input  wire  [7:0] data,
	input  wire [12:0] rdaddress,
	input  wire [12:0] wraddress,
	input  wire        wren,
	output reg   [7:0] q
);

(* ramstyle = "M20K" *) reg [7:0] mem [0:8191];
reg [7:0] mem_q = 8'd0;
integer n;
initial begin
	q = 8'd0;
	for (n = 0; n < 8192; n = n + 1) mem[n] = 8'd0;
end

always @(posedge clock) begin
	if (wren) mem[wraddress] <= data;
	mem_q <= mem[rdaddress];
	q     <= mem_q;
end

endmodule


// The teletype's text. 2048 words: the DE10 declares 2000, but the 32nd line is at 1984 to 2047.
module pdp1_terminal_fb (
	input  wire        clock,
	input  wire  [7:0] data,
	input  wire [10:0] rdaddress,
	input  wire [10:0] wraddress,
	input  wire        wren,
	output reg   [7:0] q
);

(* ramstyle = "M20K" *) reg [7:0] mem [0:2047];
reg [7:0] mem_q = 8'd0;
integer n;
initial begin
	q = 8'd0;
	for (n = 0; n < 2048; n = n + 1) mem[n] = 8'd0;
end

always @(posedge clock) begin
	if (wren) mem[wraddress] <= data;
	mem_q <= mem[rdaddress];
	q     <= mem_q;
end

endmodule


// The CRT's blur line: exactly 1685 registers of delay. Written at edge n, read at n + 1683, in q at n + 1684.
module line_shift_register (
	input  wire       clock,
	input  wire [7:0] shiftin,
	output wire [7:0] shiftout,
	output wire [7:0] taps
);

(* ramstyle = "M20K, no_rw_check" *) reg [7:0] mem [0:2047];
reg  [10:0] ptr = 11'd0;
wire [10:0] rd  = ptr - 11'd1683;
reg   [7:0] mem_q = 8'd0, q = 8'd0;
integer n;
initial for (n = 0; n < 2048; n = n + 1) mem[n] = 8'd0;

always @(posedge clock) begin
	ptr   <= ptr + 11'd1;
	mem[ptr] <= shiftin;
	mem_q <= mem[rd];
	q     <= mem_q;
end

assign shiftout = q;
assign taps     = q;

endmodule


// 1024 pixels between taps, 8 taps: the taps are written back one place up. Written at edge n, read at n + 1022
// (two places ahead of the write), in q at n + 1023: 1024 registers. taps[31:0] is the first tap, shiftout the last.
module pixel_ring_buffer (
	input  wire         clock,
	input  wire  [31:0] shiftin,
	output wire  [31:0] shiftout,
	output wire [255:0] taps
);

(* ramstyle = "M20K, no_rw_check" *) reg [255:0] mem [0:1023];
reg    [9:0] ptr = 10'd0;
wire   [9:0] rd  = ptr + 10'd2;
reg  [255:0] mem_q = 256'd0, q = 256'd0;
integer n;
initial for (n = 0; n < 1024; n = n + 1) mem[n] = 256'd0;

always @(posedge clock) begin
	ptr   <= ptr + 10'd1;
	mem[ptr] <= {q[223:0], shiftin};
	mem_q <= mem[rd];
	q     <= mem_q;
end

assign taps     = q;
assign shiftout = q[255:224];

endmodule


// 4K words of main memory, from spacewar.mif. Port A is the CPU's: it reads its own write's new data. Port B only
// writes, and only while the CPU is in reset (PDP1.sv), so one write port serves both. q_b is not used.
module pdp1_main_ram (
	input  wire [11:0] address_a,
	input  wire [11:0] address_b,
	input  wire        clock_a,
	input  wire        clock_b,
	input  wire [17:0] data_a,
	input  wire [17:0] data_b,
	input  wire        wren_a,
	input  wire        wren_b,
	output reg  [17:0] q_a,
	output wire [17:0] q_b
);

wire [17:0] ram_q;
wire [11:0] wr_addr = wren_b ? address_b : address_a;
wire [17:0] wr_data = wren_b ? data_b    : data_a;

// clock_b is clock_a's net in PDP1.sv
a5_dpram_difclk #(.addr_width_a(12), .data_width_a(18), .addr_width_b(12), .data_width_b(18),
	.mem_init_file("spacewar.mif")) ram (
	.clock0(clock_a), .address_a(wr_addr), .data_a(wr_data), .enable_a(1'b1), .wren_a(wren_a | wren_b), .q_a(), .cs_a(1'b1),
	.clock1(clock_a), .address_b(address_a), .data_b(18'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(ram_q), .cs_b(1'b1));

// The RAM's answer to a read of the word being written is undefined, so that word goes round it, in the same clock.
reg         fwd   = 1'b0;
reg  [17:0] fwd_d = 18'd0;
initial q_a = 18'd0;
always @(posedge clock_a) begin
	fwd   <= (wren_a | wren_b) && wr_addr == address_a;
	fwd_d <= wr_data;
	q_a   <= fwd ? fwd_d : ram_q;
end

assign q_b = 18'd0;

endmodule


// 34 by 17 bits, unsigned, restoring, two quotient bits a clock: the answer comes 17 clocks after the operands. The CPU
// gives it 47 (de25/NOTES.md, "The divider"). The answer for a zero divisor is never used.
module pdp1_cpu_alu_div (
	input  wire        in_clock,
	input  wire [16:0] denom,
	input  wire [33:0] numer,
	output wire [33:0] quotient,
	output wire [16:0] remain
);

// {remainder, divisor, dividend bits left with the quotient bits below them}
localparam STAGES = 17;
reg  [67:0] st [1:STAGES];

function automatic [67:0] step;
	input [67:0] s;
	reg   [17:0] r;
	reg   [16:0] rem, den;
	reg   [33:0] nq;
	reg          ge;
	integer      k;
	begin
		{rem, den, nq} = s;
		for (k = 0; k < 2; k = k + 1) begin
			r   = {rem, nq[33]};
			ge  = r >= {1'b0, den};
			r   = ge ? r - {1'b0, den} : r;
			rem = r[16:0];
			nq  = {nq[32:0], ge};
		end
		step = {rem, den, nq};
	end
endfunction

integer i;
always @(posedge in_clock) begin
	st[1] <= step({17'd0, denom, numer});
	for (i = 2; i <= STAGES; i = i + 1) st[i] <= step(st[i-1]);
end

assign quotient = st[STAGES][33:0];
assign remain   = st[STAGES][67:51];

endmodule

`default_nettype wire
