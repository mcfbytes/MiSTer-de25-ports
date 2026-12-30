// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/snk_ram.sh: the DE25 forms of small parts beside the DE10's: the RAMs of snk_ram_a5.sv with an enable against dual_port_ram on a made
// clock; segment and download_buffer of snk_rom_a5.sv against GHDL netlists of the VHDL; the black lines against upstream's own scanlines.v.
`timescale 1ns/1ps
module snk_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer bad = 0, n = 0;
task fail(input [8*30:1] s); begin bad = bad + 1; if (bad < 8) $display("FAIL %0s at %0t", s, $time); end endtask

// a made clock: rises with clk when ce was high in the period before it
reg ce = 0; reg g = 0; always @(negedge clk) g <= ce; wire mck = clk & g;

// ---- a CPU's RAM with a reader on clk, and a ROM written on clk and read on the made clock
reg [5:0] aa = 0, ab = 0; reg [7:0] da = 0; reg wa = 0; wire [7:0] qa, qb, qa0, qb0;
snk_cpuram #(.LEN(64)) u_cpu(.clk(clk), .ce_a(ce), .address_a(aa), .wren_a(wa), .data_a(da), .q_a(qa), .address_b(ab), .q_b(qb));
dual_port_ram #(.LEN(64)) r_cpu(.clock_a(mck), .address_a(aa), .wren_a(wa), .data_a(da), .q_a(qa0), .clock_b(clk), .address_b(ab), .wren_b(1'b0), .data_b(8'd0), .q_b(qb0));
reg [5:0] ra = 0, wb = 0; reg [15:0] dw = 0; reg we = 0; wire [15:0] qr, qr0;
snk_sdp #(.LEN(64), .DW(16)) u_rom(.clk(clk), .we(we), .wa(wb), .wd(dw), .re(ce), .ra(ra), .q(qr));
dual_port_ram #(.LEN(64), .DATA_WIDTH(16)) r_rom(.clock_a(mck), .address_a(ra), .wren_a(1'b0), .data_a(16'd0), .q_a(qr0), .clock_b(clk), .address_b(wb), .wren_b(we), .data_b(dw), .q_b());

// ---- a RAM with two writers, never both at once
reg wx = 0; wire [7:0] qc, qd, qc0, qd0;
snk_dualram #(.LEN(64)) u_two(.clk(clk), .ce_a(ce), .address_a(aa), .wren_a(wa), .data_a(da), .q_a(qc), .address_b(ab), .wren_b(wx && !(wa && ce)), .data_b(dw[7:0]), .q_b(qd));
dual_port_ram #(.LEN(64)) r_two(.clock_a(mck), .address_a(aa), .wren_a(wa), .data_a(da), .q_a(qc0), .clock_b(clk), .address_b(ab), .wren_b(wx && !(wa && ce)), .data_b(dw[7:0]), .q_b(qd0));

// ---- three segments and the download buffer
reg rst = 1, cs = 0, oe = 1, ack = 0, val = 0, bwe = 0; reg [31:0] cd = 0; reg [19:0] ad = 0; reg [7:0] bd = 0;
wire [22:0] ca [0:5]; wire [5:0] rq, ht; wire [15:0] d16, d16_0; wire [7:0] d8, d8_0; wire [31:0] d32, d32_0;
segment #(.ROM_ADDR_WIDTH(17), .ROM_DATA_WIDTH(16), .ROM_OFFSET(24'h040000)) u16(.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[0]), .ctrl_req(rq[0]), .ctrl_hit(ht[0]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad[16:0]), .rom_data(d16));
segment #(.ROM_ADDR_WIDTH(17), .ROM_DATA_WIDTH(8),  .ROM_OFFSET(24'h0a0000)) u8 (.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[1]), .ctrl_req(rq[1]), .ctrl_hit(ht[1]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad[16:0]), .rom_data(d8));
segment #(.ROM_ADDR_WIDTH(20), .ROM_DATA_WIDTH(32), .ROM_OFFSET(24'h100000)
`ifdef STAGE
	, .REGISTER_REQUEST(1)
`endif
	) u32(.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[2]), .ctrl_req(rq[2]), .ctrl_hit(ht[2]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad), .rom_data(d32));
segment16 r16(.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[3]), .ctrl_req(rq[3]), .ctrl_hit(ht[3]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad[16:0]), .rom_data(d16_0));
segment8  r8 (.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[4]), .ctrl_req(rq[4]), .ctrl_hit(ht[4]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad[16:0]), .rom_data(d8_0));
segment32 r32(.reset(rst), .clk(clk), .cs(cs), .oe(oe), .ctrl_addr(ca[5]), .ctrl_req(rq[5]), .ctrl_hit(ht[5]), .ctrl_ack(ack), .ctrl_valid(val), .ctrl_data(cd), .rom_addr(ad), .rom_data(d32_0));
wire [31:0] bo, bo0; wire bv, bv0; reg brst = 1;
download_buffer #(.SIZE(4)) ub(.reset(brst), .clk(clk), .din(bd), .dout(bo), .we(bwe), .valid(bv));
download_buffer4 rb(.reset(brst), .clk(clk), .din(bd), .dout(bo0), .we(bwe), .valid(bv0));

// ---- the black lines: upstream's module gives its output three clocks later
reg hs = 0, vs = 0, on = 0; reg [23:0] px = 0; wire [23:0] bl, up; reg [23:0] b1, b2, b3;
snk_black_lines u_bl(.clk(clk), .on(on), .hs(hs), .vs(vs), .din(px), .dout(bl));
scanlines_up r_bl(.clk(clk), .scanlines(on ? 3'd4 : 3'd0), .din(px), .hs_in(hs), .vs_in(vs), .de_in(1'b1), .ce_in(1'b1), .dout(up), .hs_out(), .vs_out(), .de_out(), .ce_out());
always @(posedge clk) begin b1 <= bl; b2 <= b1; b3 <= b2; end

reg seen = 0;
always @(negedge clk) if (n > 40) begin
	if (qa !== qa0) fail("the CPU's port"); if (qb !== qb0) fail("the video's port"); if (qr !== qr0) fail("the ROM"); if (qc !== qc0 || qd !== qd0) fail("two writers");
	if (ca[0] !== ca[3] || ca[1] !== ca[4] || ca[2] !== ca[5]) fail("a segment's address");
	if (rq[2:0] !== rq[5:3]) fail("a segment's request"); if (seen && ht[2:0] !== ht[5:3]) fail("a segment's hit");
	if (seen && (d16 !== d16_0 || d8 !== d8_0 || d32 !== d32_0)) fail("a segment's data");
	if (bv !== bv0) fail("the buffer's valid"); if (bv && bo !== bo0) fail("the buffer's word");
	if (b3 !== up) fail("the black lines");
end
initial begin
	for (n = 0; n < 200000; n = n + 1) begin
		@(posedge clk); #1;
		ce = ($random & 3) == 0; aa = $random; ab = ($random & 1) ? aa : $random; da = $random; wa = $random; ra = $random; wb = $random; dw = $random; we = $random; wx = $random;
		rst = n < 10 || ($random & 1023) == 0; cs = ($random & 7) != 0; oe = ($random & 15) != 0; ack = ($random & 7) == 0; val = ($random & 7) == 0; cd = $random;
		if (($random & 3) == 0) ad = $random & 20'h8000f; bd = $random; bwe = $random; brst = n < 10 || ($random & 255) == 0;
		hs = ($random & 7) == 0; vs = ($random & 63) == 0; px = $random; if ((n & 1023) == 0) on = $random;
		if (val && !ack && !rst) seen = 1;
	end
	if (bad == 0) $display("PASS snk_ram: %0d clocks", n); else $display("FAIL snk_ram: %0d wrong", bad);
	$finish;
end
endmodule
