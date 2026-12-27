// SPDX-License-Identifier: GPL-3.0-or-later
// The core's own RAM and FIFO forms against reference models written from upstream's text: the track buffer's bit port next
// to its byte port (iecdrv_bitmem), the tape FIFO (tap_fifo, upstream's scfifo) and the OPL command FIFO between two
// unrelated clocks (opl3_fifo, upstream's show-ahead dcfifo).
`timescale 1ps/1ps
// altera_syncram as ram_a5.sv uses it here: port A writes, port B reads one clock later, a colliding read is undefined
module altera_syncram #(parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8,
	numwords_b = 256, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
(input clock0, input clock1, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a,
	input [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b, output [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i; initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
assign q_a = 0;
time tw = 0; reg [widthad_a-1:0] aw = 0;
always @(posedge clock0) if (wren_a) begin mem[address_a] <= data_a; tw = $time; aw = address_a; end
always @(posedge clock1) q_b <= (wren_a && address_a == address_b) || (tw != 0 && $time - tw < 200 && aw == address_b) ?
	{width_b{1'bx}} : mem[address_b];
endmodule

module c64_ram_tb;
parameter integer N = 200000, SEED = 1, T48 = 21146;
reg clk = 0; always #15859 clk = ~clk;
reg clk48 = 0; initial begin #4321; forever #(T48 / 2) clk48 = ~clk48; end
integer bad = 0, seed = SEED, seed2 = SEED + 5, seed3 = SEED + 9;
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask

// ---- the track buffer, 16 bytes of it: byte writes at any time, a bit write at most each 4 clocks
localparam A = 4;
reg  [A-1:0] aa = 0; reg [7:0] da = 0; reg wa = 0; wire [7:0] qa;
reg  [A+2:0] ab = 0; reg db = 0, wb = 0; wire qb;
iecdrv_bitmem #(A) bm(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa),
	.clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb));
reg  [7:0] m [0:(1<<A)-1];
reg  [7:0] ea = 0; reg eb = 0, va = 0, vb = 0;
reg  [A-1:0] aa1 = 0; reg [7:0] da1 = 0; reg wa1 = 0, wa2 = 0; reg [A+2:0] ab1 = 0; reg db1 = 0, wb1 = 0, wb2 = 0, wb3 = 0;
integer i, since = 0, checked = 0, meet = 0;
initial for (i = 0; i < (1 << A); i = i + 1) begin m[i] = 0; bm.ram.mem[i] = 0; end   // an M20K without contents starts at 0
always @(posedge clk) begin
	// what was asked one clock ago takes effect now, as upstream's registered inputs do; the byte port first
	ea = m[aa1]; eb = m[ab1[A+2:3]][ab1[2:0]];
	va = !(wb1 || wb2 || wb3); vb = !wa1 && !wa2 && !(wb1 || wb2 || wb3);
	if (wa1 && wb1 && aa1 == ab1[A+2:3]) meet = meet + 1;
	if (wa1) begin m[aa1] = da1; ea = da1; end
	if (wb1) m[ab1[A+2:3]][ab1[2:0]] = db1;
	{wa2, wb3} <= {wa1, wb2}; wb2 <= wb1;
	aa1 <= aa; da1 <= da; wa1 <= wa; ab1 <= ab; db1 <= db; wb1 <= wb;
	since <= wb ? 0 : since + 1;
	aa <= $random(seed); da <= $random(seed); wa <= $unsigned($random(seed)) % 3 == 0;
	ab <= $random(seed); db <= $random(seed); wb <= !wb && since > 2 && $unsigned($random(seed)) % 3 == 0;
end
always @(negedge clk) if ($time > 1000000) begin
	if (va && qa !== ea) fail($sformatf("track buffer byte %h, wanted %h", qa, ea));
	if (vb && qb !== eb) fail($sformatf("track buffer bit %b, wanted %b", qb, eb));
	checked = checked + 1;
end

// ---- the tape FIFO
reg aclr = 1; initial #200000 aclr = 0;
reg [7:0] td = 0; reg tw = 0, tr = 0; wire te, tf; wire [7:0] tq;
tap_fifo tape(.aclr(aclr), .clock(clk), .data(td), .rdreq(tr), .wrreq(tw), .empty(te), .full(tf), .q(tq));
reg [7:0] q1[$]; reg [7:0] want1 = 0; integer nt = 0;
always @(posedge clk) if (!aclr) begin
	if (tr && !te) begin
		if (q1.size() == 0) fail("the tape FIFO gives a byte it does not have"); else want1 = q1.pop_front();
		nt = nt + 1;
	end
	if (tw && !tf) q1.push_back(td);
	td <= $random(seed2); tw <= $unsigned($random(seed2)) % 4 == 0; tr <= $unsigned($random(seed2)) % ((nt / 500) % 2 ? 8 : 3) == 0;
end
always @(negedge clk) if (!aclr) begin
	if (nt > 0 && tq !== want1) fail($sformatf("tape byte %h, wanted %h", tq, want1));
	if (tf && q1.size() != 64) fail("the tape FIFO is full early");
end

// ---- the OPL FIFO, written on clk, read on clk48
reg [9:0] od = 0; reg ow = 0, orq = 0; wire [9:0] oq; wire oe;
opl3_fifo opl(.aclr(aclr), .data(od), .rdclk(clk48), .rdreq(orq), .wrclk(clk), .wrreq(ow), .q(oq), .rdempty(oe));
reg [9:0] q2[$]; reg [9:0] w2; integer no = 0;
always @(posedge clk) if ($time > 2000000) begin
	if (ow) q2.push_back(od);
	od <= $random(seed3); ow <= q2.size() < 900 && $unsigned($random(seed3)) % 4 == 0;
end
always @(posedge clk48) begin
	if (orq && !oe) begin
		no = no + 1;
		if (q2.size() == 0) fail("the OPL FIFO gives a word it does not have");
		else begin w2 = q2.pop_front(); if (oq !== w2) fail($sformatf("OPL word %h, wanted %h", oq, w2)); end
	end
	orq <= $unsigned($random(seed3)) % ((no / 2000) % 2 ? 3 : 12) == 0;
end

initial begin
	repeat (N) @(posedge clk);
	for (i = 0; i < (1 << A); i = i + 1) if (bm.ram.mem[i] !== m[i] && !(wa1 || wb1 || wb2)) fail($sformatf("track buffer byte %0d", i));
	if (bad == 0 && checked > N / 2 && meet > 50 && nt > 1000 && no > 1000)
		$display("PASS: %0d clocks, %0d bit writes met a byte write, %0d tape bytes, %0d OPL words", checked, meet, nt, no);
	else $display("FAIL: %0d bad, %0d meets, %0d tape bytes, %0d OPL words", bad, meet, nt, no);
	$finish;
end
endmodule
