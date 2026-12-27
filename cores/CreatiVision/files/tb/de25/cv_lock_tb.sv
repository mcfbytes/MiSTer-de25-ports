// SPDX-License-Identifier: GPL-3.0-or-later
// The whole console, rtl/cr_top.sv, on a test program: prints a hash of every output for each 4096 clocks. tb/de25/cv_lock.sh
// builds it from the DE10 text and from the DE25 text, whose RAMs give a random byte wherever the M20K's answer is open.
`timescale 1ns/1ps
module spram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ", mem_name = "MEM")
(
	input  wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data, input wire enable, wren, cs,
	output wire [data_width-1:0] q
);
reg [data_width-1:0] mem [0:2**addr_width-1];
reg [data_width-1:0] q0 = 0;
reg [31:0] junk = 32'h1234567;
integer i, open = 0, age = 1000;
initial for (i = 0; i < 2**addr_width; i = i + 1) mem[i] = 0;
assign q = cs ? q0 : {data_width{1'b1}};
always @(posedge clock) begin
	if (wren) mem[address] <= data;
	q0 <= wren ? data : mem[address];               // the DE10's: new data
	age <= wren ? 0 : age + 1;
	if (wren) open <= open + 1;
`ifdef MISTER_DE25
	junk <= {junk[30:0], junk[31] ^ junk[21] ^ junk[1] ^ junk[0]};
	if (wren) q0 <= junk[data_width-1:0];
`ifdef CV_FAULT_STALE
	if (wren || age < `CV_FAULT_STALE) q0 <= junk[data_width-1:0];     // planted: open for longer than the write
`endif
`endif
end
endmodule

module cv_lock_tb;
reg clk = 0, reset = 1, nmi = 0, pal = 0, ca1 = 0, border = 0;
always #5 clk = ~clk;
reg  [7:0] pb_in = 8'hFF, pa_rnd = 8'hFF;
reg [15:0] rom_size = 16'hFFFF;
reg  [1:0] bank = 0, page0 = 0;
wire [7:0] pa_out, pb_out, cart_dout, r, g, b, rom_do;
wire [1:0] cart_write;
wire [15:0] rom_addr, audio;
wire ca2, vs, hs, vb, hb, ce;
reg [7:0] rom [0:16383];
reg [7:0] boot_do = 0;
always @(posedge clk) boot_do <= rom[rom_addr[13:0]];

creativision dut(.clk(clk), .reset(reset), .pb_in(pb_in), .pa_in({ca1, pa_out[6:0] & pa_rnd[6:0]}), .nmi(nmi), .pal(pal), .key_mask(16'd0),
	.rom_do(rom_do), .boot_do(boot_do), .rom_size(rom_size), .bank_mode(bank), .page0_mode(page0), .ca1_in(ca1), .border(border),
	.pa_out(pa_out), .pb_out(pb_out), .ca2_out(ca2), .cart_dout(cart_dout), .cart_write(cart_write), .rom_addr(rom_addr),
	.audio(audio), .red(r), .green(g), .blue(b), .VSync(vs), .HSync(hs), .VBlank(vb), .HBlank(hb), .ce_pix(ce));
spram #(.addr_width(15)) cart(.clock(clk), .address(rom_addr[14:0]), .data(cart_dout), .enable(1'b1), .wren(|cart_write), .cs(1'b1), .q(rom_do));

reg [31:0] rnd = 32'hACE1;
reg [63:0] h = 64'hcbf29ce484222325;
reg        rst_d = 1, vs_d = 0;
reg  [7:0] pa_d = 0;
reg [15:0] au_d = 0;
reg [23:0] rgb_d = 0;
integer n = 0, frames = 0, pic = 0, pach = 0, snd = 0, vrd = 0, total = 8000000;
string f;
initial begin
	void'($value$plusargs("ROM=%s", f)); $readmemh(f, rom);
	void'($value$plusargs("CLOCKS=%d", total));
	void'($value$plusargs("PAL=%d", pal)); void'($value$plusargs("BORDER=%d", border));
	void'($value$plusargs("SIZE=%h", rom_size)); void'($value$plusargs("BANK=%d", bank)); void'($value$plusargs("PAGE0=%d", page0));
end
always @(negedge clk) begin
	n = n + 1;
	rnd = {rnd[30:0], rnd[31] ^ rnd[21] ^ rnd[1] ^ rnd[0]};
	// the first clock of a reset: the DE10's line counter is loaded before the edge, the DE25's by it
	if (!(reset && !rst_d)) begin
		h = (h ^ {r, g, b, pa_out, pb_out, cart_dout, ca2, vs, hs, vb, hb, ce, cart_write, 8'd0}) * 64'h100000001b3;
		h = (h ^ {rom_addr, audio, 32'd0}) * 64'h100000001b3;
		h = h ^ (h >> 29);
	end
	rst_d = reset;
	if (vs && !vs_d) frames = frames + 1;
	if ({r, g, b} != rgb_d) pic = pic + 1;
	if (pa_out != pa_d) pach = pach + 1;
	if (audio != au_d) snd = snd + 1;
	if (dut.sys_ram_cs_n == 0 || dut.vdp_rcs_n == 0) vrd = vrd + 1;
	vs_d = vs; pa_d = pa_out; au_d = audio; rgb_d = {r, g, b};
	if (n % 4096 == 0) $display("H %0d %h", n, h);
	if (n >= total) begin
		$display("COVER frames %0d, picture changes %0d, port A changes %0d, sound changes %0d", frames, pic, pach, snd);
		$display("OPEN reads during a write: video %0d, zero page %0d, cartridge %0d", dut.vidram.open, dut.sysram.open, cart.open);
		$display("DONE"); $finish;
	end
	// inputs move after the comparison: resets now and then, NMI, keys, tape
	reset <= n < 3000 || (n % 1500007) < 1 + (n / 1500007) * 45;
	nmi   <= (n % 700001) > 690000;
	if (n % 5003 == 0) begin pb_in <= rnd[7:0]; pa_rnd <= rnd[15:8]; end
	if (n % 1777 == 0) ca1 <= rnd[20];
end
endmodule
