// SPDX-License-Identifier: GPL-3.0-or-later
// The DE25 forms of the changed RAMs beside the DE10 text: the sprite line buffer (96 and 32 MHz), dpramv, dpramv_cen
// (held read data) and the two ram.sv forms. A word one port writes while the other touches it is defined on neither board.
`timescale 1ns/1ps
module irem_ram_tb;
reg clk96 = 0, clk32 = 0;
integer ph = 0;
// 32 MHz from every third edge of 96 MHz, both set in one step so the edges coincide
always begin
	#5 begin clk96 = 1; if (ph == 0) clk32 = 1; end
	#5 begin clk96 = 0; if (ph == 1) clk32 = 0; ph = (ph + 1) % 3; end
end

integer bad_lb = 0, bad_dp = 0, bad_cen = 0, bad_be = 0, bad_un = 0, n = 0, drawn = 0, lit = 0, i;

// ---- the sprite line buffer
reg        ce_pix = 0, v0 = 0, nl = 0, req = 0;
reg [63:0] data = 0;
reg  [3:0] color = 0;
reg  [9:0] pos = 0;
wire       ack, ack10;
wire [7:0] pix, pix10;
line_buffer      lb   (.CLK_32M(clk32), .CLK_96M(clk96), .CE_PIX(ce_pix), .V0(v0), .NL(nl), .wr_req(req), .wr_ack(ack),
	.data_in(data), .color_in(color), .position_in(pos), .pixel_out(pix));
line_buffer_de10 lb10 (.CLK_32M(clk32), .CLK_96M(clk96), .CE_PIX(ce_pix), .V0(v0), .NL(nl), .wr_req(req), .wr_ack(ack10),
	.data_in(data), .color_in(color), .position_in(pos), .pixel_out(pix10));

integer t = 0;
always @(posedge clk32) begin
	t <= t + 1;
	ce_pix <= (t % 4) == 2;
	if ((t % (4 * 384)) == 5) v0 <= !v0;
	if ((t % (4 * 384 * 40)) == 7) nl <= $urandom;
end
always @(posedge clk96) if (req == ack && $urandom % 8 == 0) begin
	req <= !req; data <= {$urandom, $urandom}; color <= $urandom;
	pos <= 249 + ($urandom % 400); drawn <= drawn + 1;
end
always @(negedge clk32) if (t > 4 * 384 * 8) begin
	n = n + 1;
	if (pix !== pix10) begin bad_lb = bad_lb + 1; if (bad_lb <= 4) $display("FAIL line buffer: %h, DE10 %h at %0t", pix, pix10, $time); end
	if (^pix10 !== 1'bx && pix10 != 8'd0 && pix10 === pix) lit = lit + 1;
	if (ack !== ack10) bad_lb = bad_lb + 1;
end

// ---- the one-clock forms
reg         wa = 0, wb = 0, cea = 0, ceb = 0;
reg   [5:0] aa = 0, ab = 1;
reg  [15:0] da = 0, db = 0;
reg   [1:0] bea = 3, beb = 3;
wire [15:0] qa, qb, qa10, qb10, ca, cb, ca10, cb10, ea, eb, ea10, eb10, ua, ub, ua10, ub10;
dpramv      #(.width_a(16), .widthad_a(6)) dp   (.clock_a(clk32), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa), .clock_b(clk32), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb));
dpramv_de10 #(.width_a(16), .widthad_a(6)) dp10 (.clock_a(clk32), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa10), .clock_b(clk32), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb10));
dpramv_cen      #(.width_a(16), .widthad_a(6)) cn   (.clock_a(clk32), .cen_a(cea), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(ca), .clock_b(clk32), .cen_b(ceb), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(cb));
dpramv_cen_de10 #(.width_a(16), .widthad_a(6)) cn10 (.clock_a(clk32), .cen_a(cea), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(ca10), .clock_b(clk32), .cen_b(ceb), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(cb10));
dualport_ram_be      #(.BYTES(2), .WIDTHAD(6)) be   (.clock_a(clk32), .wren_a(wa), .byteena_a(bea), .address_a(aa), .data_a(da), .q_a(ea), .clock_b(clk32), .wren_b(wb), .byteena_b(beb), .address_b(ab), .data_b(db), .q_b(eb));
dualport_ram_be_de10 #(.BYTES(2), .WIDTHAD(6)) be10 (.clock_a(clk32), .wren_a(wa), .byteena_a(bea), .address_a(aa), .data_a(da), .q_a(ea10), .clock_b(clk32), .wren_b(wb), .byteena_b(beb), .address_b(ab), .data_b(db), .q_b(eb10));
// the same RAM as one of two-byte words, this port's first text, which Quartus Prime Pro made of registers
wire [15:0] fa, fb;
a5_tdp #(.ABITS(6), .BYTES(2), .BSIZE(8)) be1 (.clock(clk32), .address_a(aa), .data_a(da), .wren_a(wa), .byteena_a(bea), .q_a(fa), .address_b(ab), .data_b(db), .wren_b(wb), .byteena_b(beb), .q_b(fb));
dualport_ram_unreg      #(.WIDTH(16), .WIDTHAD(6)) un   (.clock_a(clk32), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(ua), .clock_b(clk32), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(ub));
dualport_ram_unreg_de10 #(.WIDTH(16), .WIDTHAD(6)) un10 (.clock_a(clk32), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(ua10), .clock_b(clk32), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(ub10));

reg [5:0] x, y;
integer m = 0;
always @(negedge clk32) begin
	m = m + 1;
	// the first 64 clocks fill every word (port A), so that no word is compared before it was written
	x = m <= 64 ? m - 1 : $urandom;
	y = $urandom; if (y == x) y = x + 1;
	aa <= x; ab <= y; da <= $urandom; db <= $urandom; bea <= m <= 64 ? 2'd3 : $urandom; beb <= $urandom;
	wa <= m <= 64 || $urandom % 2; wb <= m > 64 && $urandom % 3 == 0; cea <= m <= 64 || $urandom % 3 != 0; ceb <= m > 64 && $urandom % 3 != 0;
	if (m > 140) begin
		if ({qa, qb} !== {qa10, qb10}) bad_dp = bad_dp + 1;
		if ({ca, cb} !== {ca10, cb10}) bad_cen = bad_cen + 1;
		if ({ea, eb} !== {fa, fb}) bad_be = bad_be + 1;
		if ({ea, eb} !== {ea10, eb10}) bad_be = bad_be + 1;
		if ({ua, ub} !== {ua10, ub10}) bad_un = bad_un + 1;
	end
end

initial begin
	// registers upstream leaves without a start value
	#1 lb.wr_ack = 0; lb10.wr_ack = 0; lb.scan_buffer = 0; lb10.scan_buffer = 0;
	#(5_000_000);
	$display("line buffer: %0d pixels compared, %0d lit, %0d sprites drawn, %0d unlike; dpramv %0d, dpramv_cen %0d, be %0d, unreg %0d unlike in %0d clocks",
		n, lit, drawn, bad_lb, bad_dp, bad_cen, bad_be, bad_un, m);
	if (bad_lb + bad_dp + bad_cen + bad_be + bad_un == 0 && lit > 1000 && m > 10000 && drawn > 1000) $display("PASS");
	else $display("FAIL");
	$finish;
end
endmodule
