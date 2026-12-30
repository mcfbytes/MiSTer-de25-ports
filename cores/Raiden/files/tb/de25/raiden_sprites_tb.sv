// SPDX-License-Identifier: GPL-3.0-or-later
// The sprite path (table buffer, renderer, cache, DDR client) of both boards, each on a DDR port with its own read time.
// Lists both can finish must give the same pixels on every line. Then K sprites on one line, every tile a cache miss:
// the largest K each board finishes before the next line starts. A line is 5120 clocks of 80 MHz.
`timescale 1ns/1ps
module raiden_side #(parameter integer LAT = 14, parameter bit OLD = 0) (
	input clk, reset, input [19:0] cpu_addr, input cpu_wr, input [15:0] cpu_dout, input vbl, new_line, ce_pix,
	input [9:0] hpos, input [8:0] vpos, input flip, output opaque, output [10:0] pen, output [1:0] pri, output done);
	ddr_if d(); ssbus_if ss();
	assign ss.data = 0, ss.addr = 0, ss.select = 8'hff, ss.write = 0, ss.read = 0, ss.query = 0;
	wire [10:0] sa; wire [27:0] ra; wire [63:0] rd, cd; wire rq, ak, cv, req; wire [23:0] ca; wire [3:0] st;
	reg reqp = 0; always @(posedge clk) reqp <= req;
	generate if (OLD) begin : g
		wire [15:0] sd;
		raiden_sprite_mainbus_de10 bus(.clk, .reset, .cpu_addr, .cpu_rd(1'b0), .cpu_wr, .cpu_be(2'b11), .cpu_dout, .sprite_memrq(cpu_wr), .DOUT(),
			.DOUT_VALID(), .vblank_rising(vbl), .spr_vram_addr(sa), .spr_vram_data(sd), .ss_spr(ss));
		Raiden_sprite_renderer_de10 r(.clk, .reset, .ce_pix, .hpos, .vpos, .de(1'b1), .layer_en(1'b1), .new_line, .flip_screen(flip), .xoff(10'sd0),
			.yoff(-10'sd16), .decode_mode(5'd0), .spr_addr(sa), .spr_data(sd), .rom_req(req), .rom_addr(ca), .rom_data(cd), .rom_valid(cv),
			.opaque, .pen_index(pen), .pri_code(pri));
		assign st = r.sc_state;
	end else begin : g
		wire [63:0] sd;
		raiden_sprite_mainbus bus(.clk, .reset, .cpu_addr, .cpu_rd(1'b0), .cpu_wr, .cpu_be(2'b11), .cpu_dout, .sprite_memrq(cpu_wr), .DOUT(),
			.DOUT_VALID(), .vblank_rising(vbl), .spr_vram_addr(sa), .spr_vram_data(sd), .ss_spr(ss));
		Raiden_sprite_renderer r(.clk, .reset, .ce_pix, .hpos, .vpos, .de(1'b1), .layer_en(1'b1), .new_line, .flip_screen(flip), .xoff(10'sd0),
			.yoff(-10'sd16), .decode_mode(5'd0), .spr_addr(sa), .spr_data(sd), .rom_req(req), .rom_addr(ca), .rom_data(cd), .rom_valid(cv),
			.opaque, .pen_index(pen), .pri_code(pri));
		assign st = r.sc_state;
	end endgenerate
	assign done = st == 4'd13;
	raiden_sprite_rom_cache cache(.clk, .reset, .req_addr(ca), .req_pulse(req & ~reqp), .resp_data(cd), .resp_valid(cv),
		.ddr_addr(ra), .ddr_req(rq), .ddr_data(rd), .ddr_ack(ak));
	raiden_sprite_ddr_client cl(.clk, .wraddr(28'd0), .din(16'd0), .we_byte(1'b0), .we_req(1'b0), .we_ack(), .rdaddr(ra), .dout(rd),
		.rd_req(rq), .rd_ack(ak), .ddr(d));
	// the DDR: LAT clocks to a read's first word, then a word a clock
	integer t = 0, left = 0; reg [28:0] a = 0;
	function automatic [63:0] rom(input [28:0] x); reg [63:0] h; h = {x, 3'd0} * 64'h9E3779B97F4A7C15; rom = h ^ (h >> 29); endfunction
	assign d.busy = 1'b0;
	initial begin d.rdata_ready = 0; d.rdata = 0; end
	always @(posedge clk) begin
		d.rdata_ready <= 0;
		if (d.read) begin a <= d.addr[31:3]; left <= {24'd0, d.burstcnt}; t <= LAT - 1; end
		else if (t > 1) t <= t - 1;
		else if (left > 0) begin d.rdata_ready <= 1; d.rdata <= rom(a); a <= a + 1; left <= left - 1; end
	end
endmodule

module raiden_sprites_tb;
	parameter integer L10 = 14, L25 = 33;
	reg clk = 0; always #6.25 clk = ~clk;
	reg reset = 1, wr = 0, vbl = 0, nl = 0, ce = 0, flip = 0;
	reg [19:0] ad = 0; reg [15:0] din = 0; reg [9:0] hpos = 0; reg [8:0] vpos = 9'd300;
	wire o0, o1, dn0, dn1; wire [10:0] p0, p1; wire [1:0] r0, r1;
	raiden_side #(.LAT(L10), .OLD(1)) u10(.clk, .reset, .cpu_addr(ad), .cpu_wr(wr), .cpu_dout(din), .vbl, .new_line(nl), .ce_pix(ce), .hpos, .vpos, .flip,
		.opaque(o0), .pen(p0), .pri(r0), .done(dn0));
	raiden_side #(.LAT(L25), .OLD(0)) u25(.clk, .reset, .cpu_addr(ad), .cpu_wr(wr), .cpu_dout(din), .vbl, .new_line(nl), .ce_pix(ce), .hpos, .vpos, .flip,
		.opaque(o1), .pen(p1), .pri(r1), .done(dn1));
	reg [15:0] tab [0:2047];
	integer i, f, x, y, k, bad = 0, seen = 0, late0 = 0, late1 = 0, k0 = 0, k1 = 0;
	reg cmp = 0;
	task load; begin                                            // the table, through both buffers
		for (i = 0; i < 2048; i = i + 1) begin @(negedge clk); wr = 1; ad = 20'h07000 + i * 2; din = tab[i]; end
		@(negedge clk) wr = 0;
		repeat (2) begin @(negedge clk) vbl = 1; @(negedge clk) vbl = 0; repeat (2100) @(negedge clk); end
	end endtask
	task line(input integer v); begin                           // new_line, then 320 pixels of 16 clocks
		vpos = v;
		for (x = 0; x < 320; x = x + 1) begin
			hpos = x; ce = 0; nl = x == 0;
			if (x == 0) begin if (!dn0 && cmp) late0 = late0 + 1; if (!dn1 && cmp) late1 = late1 + 1; end
			@(negedge clk) nl = 0;
			repeat (14) @(negedge clk);
			if (cmp && x < 256) begin seen = seen + o0; if ({o0, p0, r0} !== {o1, p1, r1}) bad = bad + 1; end
			ce = 1; @(negedge clk) ce = 0;
		end
	end endtask
	initial begin
		repeat (20) @(negedge clk); reset = 0; repeat (1200) @(negedge clk);
		for (f = 0; f < 6; f = f + 1) begin
			flip = f[0];
			for (i = 0; i < 512; i = i + 1) begin                 // about 3, 6 or 12 sprites a line
				tab[4*i]   = $urandom; tab[4*i][15] = $urandom % (f < 2 ? 8 : f < 4 ? 4 : 2) == 0;
				tab[4*i+1] = $urandom; tab[4*i+2] = $urandom; tab[4*i+3] = $urandom;
			end
			tab[0] = 16'h8000 | 16'd100; tab[2] = 16'h4040; tab[2044] = 16'h8000 | 16'd104; tab[2046] = 16'h8044;   // first and last entry
			load; cmp = 0; line(225); line(0); cmp = 1;
			for (y = 1; y < 224; y = y + 1) line(y);
			cmp = 0;
		end
		$display("lists: %0d opaque pixels, %0d differ, lines not finished: DE10 %0d, DE25 %0d", seen, bad, late0, late1);
		flip = 0;
		for (k = 30; k < 90; k = k + 2) begin                     // K sprites on line 60, tiles no cache has seen
			reset = 1; repeat (10) @(negedge clk); reset = 0; repeat (1200) @(negedge clk);
			for (i = 0; i < 2048; i = i + 1) tab[i] = 0;
			for (i = 0; i < k; i = i + 1) begin tab[4*(i*5)] = 16'h8000 | 16'd77; tab[4*(i*5)+1] = k * 100 + i * 2; tab[4*(i*5)+2] = 16'h4000 | (i * 3); end
			load; line(59); line(60);
			@(negedge clk);
			if (dn0 && k0 == k - 2 || k == 30 && dn0) k0 = k;
			if (dn1 && k1 == k - 2 || k == 30 && dn1) k1 = k;
		end
		$display("all misses, sprites a line finished in time: DE10 (%0d clocks a read) %0d, DE25 (%0d) %0d", L10, k0, L25, k1);
		if (bad == 0 && seen > 50000 && late0 == 0 && late1 == 0 && k1 >= k0 && k0 >= 40) $display("PASS"); else $display("FAIL");
		$finish;
	end
endmodule
