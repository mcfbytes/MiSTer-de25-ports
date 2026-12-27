// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_ddram_tb.sv -- bench of the 3DO core's DDR master on DDRAM2 (p3do_ddram.sh)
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


// rtl/ddram.sv under MISTER_DE25 against a memory that raises BUSY at random, also while read words return, as
// sys/de25/ddr_ll.sv may. With LL = 1 the memory is ddr_ll itself, on the framework's AXI stand-in for the LPDDR4. A reference copy of the video RAM gets every row write, flash write and single write.
`timescale 1ns/1ps
module p3do_ddram_tb;
parameter integer LL = 0;
parameter integer N = 3000;
parameter integer CAL = 2000;          // clocks of BUSY after power-up, for the memory's calibration

reg clk = 0;
always #5 clk = ~clk;
integer errors = 0, checks = 0, busy_data = 0;

// ---- the memory ----
wire        m_clk, m_rd, m_we;
wire [28:0] m_addr;
wire  [7:0] m_len, m_be;
wire [63:0] m_din;
wire        m_busy, m_rdy;
wire [63:0] m_dout;
reg         r_busy = 1, r_rdy = 0;
reg  [63:0] r_dout = 0;
reg  [63:0] mem [0:1048575];           // 8 MB: the video RAM, the BIOS at 4 MB, the backup RAM at 6 MB
reg  [63:0] rq [$];
integer     wleft = 0, cal = 0, nwr = 0, rburst = 0;
reg  [19:0] waddr;
reg         was_busy = 0;
reg [102:0] held = 0;
integer     lat = 0, blong = 0;
wire [102:0] cmd = {m_rd, m_we, m_addr, m_len, m_we ? m_din : 64'd0};
initial for (int i = 0; i < 1048576; i++) mem[i] = {32'(i) * 32'h9E3779B1, 32'(i) ^ 32'h5A5AA5A5};
always @(posedge clk) begin
	reg [19:0] a;
	if (cal < CAL) cal++;
	if (was_busy && (held[102] || held[101]) && cmd !== held) begin
		errors++; $display("FAIL a command changed under BUSY at %0t", $time);
	end
	if (!m_busy && m_we) begin
		a = (wleft != 0) ? waddr : m_addr[19:0];
		if (m_addr[28:20] != 0) begin errors++; $display("FAIL address %h", m_addr); end
		nwr++;
		if (rst && wleft != 0 && m_be == 0) rburst++;
		for (int i = 0; i < 8; i++) if (m_be[i]) mem[a][i*8 +: 8] <= m_din[i*8 +: 8];
		wleft = (wleft != 0) ? wleft - 1 : m_len - 1;
		waddr = a + 1;
	end
	if (!m_busy && m_rd) begin
		if (wleft != 0) begin errors++; $display("FAIL a read inside a write burst at %0t", $time); end
		for (int i = 0; i < m_len; i++) rq.push_back({44'd0, 20'(m_addr[19:0] + i)});
		if (rq.size() == m_len) lat = 10 + $urandom % 20;
	end
	r_rdy <= 0;
	if (lat != 0) lat--;
	else if (rq.size() != 0 && $urandom % 4 != 0) begin
		r_rdy <= 1; r_dout <= mem[20'(rq.pop_front())];
	end
	if (m_rdy && m_busy) busy_data++;
	was_busy <= m_busy; held <= cmd;
	// mostly short, at times longer than a bus cycle of the core
	if (blong != 0) blong--; else if ($urandom % 60 == 0) blong = 8 + $urandom % 24;
	r_busy   <= (cal < CAL) || blong != 0 || ($urandom % 3 == 0);
end

generate if (LL == 0) begin : g_model
	assign {m_busy, m_rdy, m_dout} = {r_busy, r_rdy, r_dout};
end
else begin : g_ll
	// 266.7 MHz (de25/ddr_fast_mhz) against the client's 100; the stand-in is calibrated after 30 us
	reg aclk = 0;
	initial begin #1.7; forever #1.875 aclk = ~aclk; end
	reg  [7:0] por = 0;
	always @(posedge aclk) if (por != 8'hFF) por <= por + 1;
	reg  [2:0] crst = 3'b111;
	wire       up;
	always @(posedge m_clk) crst <= {crst[1:0], ~up};
	wire [39:0] awa, ara;
	wire  [7:0] awl, arl;
	wire        awv, awr, wl, wv, wr, bv, arv, arr, rl, rv, rr;
	wire [255:0] wd, rd;
	wire [31:0] ws;
	ddr_ll #(.MAXB(16), .AP1(1)) port (.c_clk(m_clk), .c_rst(crst[2]), .c_req(1'b0), .c_address(m_addr), .c_burstcount(m_len),
		.c_waitrequest(m_busy), .c_readdata(m_dout), .c_readdatavalid(m_rdy), .c_read(m_rd), .c_writedata(m_din), .c_byteenable(m_be),
		.c_write(m_we), .clk(aclk), .rst(~up), .run(up), .idle(), .drained(), .oob_ev(), .rerr(), .port_open(),
		.m_awid(), .m_awaddr(awa), .m_awlen(awl), .m_awuser(), .m_awvalid(awv), .m_awready(awr),
		.m_wdata(wd), .m_wstrb(ws), .m_wlast(wl), .m_wvalid(wv), .m_wready(wr), .m_bid(5'd0), .m_bresp(2'b00), .m_bvalid(bv), .m_bready(),
		.m_arid(), .m_araddr(ara), .m_arlen(arl), .m_aruser(), .m_arvalid(arv), .m_arready(arr),
		.m_rid(5'd0), .m_rdata(rd), .m_rresp(2'b00), .m_rlast(rl), .m_rvalid(rv), .m_rready(rr));
	de25_emif_b #(.MB(18), .CAL_CYCLES(8000)) emif (.s0_axi4_clock_in(aclk), .core_init_n(&por), .s0_axi4_reset_n(up),
		.s0_axi4_awaddr(awa[29:0]), .s0_axi4_awburst(2'd1), .s0_axi4_awid(7'd0), .s0_axi4_awlen(awl), .s0_axi4_awlock(1'b0),
		.s0_axi4_awqos(4'd0), .s0_axi4_awsize(3'd5), .s0_axi4_awvalid(awv), .s0_axi4_awuser(14'd0), .s0_axi4_awprot(3'd0),
		.s0_axi4_awready(awr), .s0_axi4_araddr(ara[29:0]), .s0_axi4_arburst(2'd1), .s0_axi4_arid(7'd0), .s0_axi4_arlen(arl),
		.s0_axi4_arlock(1'b0), .s0_axi4_arqos(4'd0), .s0_axi4_arsize(3'd5), .s0_axi4_arvalid(arv), .s0_axi4_aruser(14'd0),
		.s0_axi4_arprot(3'd0), .s0_axi4_arready(arr), .s0_axi4_wdata(wd), .s0_axi4_wstrb(ws), .s0_axi4_wlast(wl), .s0_axi4_wvalid(wv),
		.s0_axi4_wready(wr), .s0_axi4_bready(1'b1), .s0_axi4_bvalid(bv), .s0_axi4_rready(rr), .s0_axi4_rdata(rd), .s0_axi4_rlast(rl),
		.s0_axi4_rvalid(rv), .s0_axi4lite_clock(aclk), .s0_axi4lite_arvalid(1'b0), .s0_axi4lite_rready(1'b1));
	initial for (int i = 0; i < 262144; i++) for (int j = 0; j < 4; j++)
		emif.mem[i][j*64 +: 64] = {32'(i*4 + j) * 32'h9E3779B1, 32'(i*4 + j) ^ 32'h5A5AA5A5};
	always @(emif.viol) if (emif.viol != 0) begin errors++; $display("FAIL the AXI rules, ddr_ll's port"); end
end endgenerate

// ---- the core's side ----
reg         rst = 1;
reg  [21:2] io_addr = 0;  reg [31:0] io_din = 0;  reg io_rd = 0;  reg [3:0] io_we = 0;  wire [31:0] io_dout;  wire io_busy;
reg  [14:1] nv_addr = 0;  reg [15:0] nv_din = 0;  reg nv_rd = 0, nv_wr = 0;             wire [15:0] nv_dout;  wire nv_busy;
reg  [19:2] la = 0, ra = 0; reg [15:0] ldin = 0, rdin = 0; wire [15:0] ldout, rdout;
reg         lras = 0, lrd = 0, rras = 0, rrd = 0; reg [1:0] lwe = 0, rwe = 0; wire busy;
reg  [19:2] bla = 0, bra = 0; reg blwr = 0, blrd = 0, brwr = 0, brrd = 0, bfw = 0;
wire  [9:2] ba; wire [63:0] bout; wire blte, brte, bbusy;
reg  [63:0] rowbuf [0:255];
integer     pos = 0;
reg  [31:0] colour = 0;
reg         row_read = 0;
reg   [8:0] row = 0;
integer     holds = 0;
wire [63:0] bin = bfw ? {2{colour}} : rowbuf[pos & 255];
ddram dut (.DDRAM_CLK(m_clk), .DDRAM_BUSY(m_busy), .DDRAM_BURSTCNT(m_len), .DDRAM_ADDR(m_addr), .DDRAM_DOUT(m_dout),
	.DDRAM_DOUT_READY(m_rdy), .DDRAM_RD(m_rd), .DDRAM_DIN(m_din), .DDRAM_BE(m_be), .DDRAM_WE(m_we), .clk(clk), .rst(rst),
	.io_addr(io_addr), .io_dout(io_dout), .io_din(io_din), .io_rd(io_rd), .io_we(io_we), .io_busy(io_busy),
	.nvram_addr(nv_addr), .nvram_dout(nv_dout), .nvram_din(nv_din), .nvram_rd(nv_rd), .nvram_wr(nv_wr), .nvram_busy(nv_busy),
	.sclk(1'b1), .laddr(la), .ldin(ldin), .ldout(ldout), .lras(lras), .lwe(lwe), .lrd(lrd),
	.raddr(ra), .rdin(rdin), .rdout(rdout), .rras(rras), .rwe(rwe), .rrd(rrd), .busy(busy),
	.bladdr(bla), .blwr(blwr), .blrd(blrd), .braddr(bra), .brwr(brwr), .brrd(brrd), .bfw(bfw), .ba(ba), .bin(bin),
	.bout(bout), .blte(blte), .brte(brte), .bbusy(bbusy));

reg  [63:0] vref [0:131071];
reg [127:0] got;
always @(posedge clk) if (blte || brte) begin
	// as rtl/vram.sv: a strobe takes the word on bout and moves on
	if (row_read) begin
		checks++;
		if (bout !== vref[{row, 8'(pos)}]) begin errors++; if (errors < 10) $display("FAIL row %h word %0d: %h, expected %h", row, pos, bout, vref[{row, 8'(pos)}]); end
	end
	pos <= pos + 1;
end

task automatic tick(input integer n); repeat (n) @(posedge clk); #1; endtask
task automatic row_write(input [8:0] r);
	for (int i = 0; i < 256; i++) begin rowbuf[i] = {$urandom, $urandom}; vref[{r, i[7:0]}] = rowbuf[i]; end
	pos = 0; bla = {r, 9'd0}; bra = {r, 9'd0}; blwr = 1; brwr = 1; tick(4); blwr = 0; brwr = 0;
	while (bbusy) tick(1); tick(4);
	if (pos != 256) begin errors++; $display("FAIL a row write took %0d words", pos); end
endtask
task automatic row_get(input [8:0] r);
	row = r; row_read = 1; pos = 0;
	for (int h = 0; h < 2; h++) begin
		bla = {r, h[0], 8'd0}; bra = bla; blrd = 1; brrd = 1; tick(2); blrd = 0; brrd = 0;
		while (bbusy) tick(1);
		tick(3);
	end
	row_read = 0;
	if (pos != 256) begin errors++; $display("FAIL a row read gave %0d words", pos); end
endtask
task automatic flash(input [8:0] r);
	colour = $urandom; bfw = 1;
	for (int i = 0; i < 16; i++) begin bla = {r, i[3:0], 5'd0}; tick(1); end
	bfw = 0;
	for (int i = 0; i < 256; i++) vref[{r, i[7:0]}] = {2{colour}};
	tick(2);
endtask
// a CPU access: the row strobe and the address first, then the write or read strobe, held while busy
task automatic cpu(input bit wr, input [19:2] a, input [1:0] lb, input [1:0] rb, input [31:0] d);
	reg [63:0] w;
	la = a; ra = a; lras = 1; rras = 1; tick(4);
	if (wr) begin
		{ldin, rdin} = d; lwe = lb; rwe = rb;
		w = vref[a[19:3]];
		if (lb[1]) w[(a[2] ? 24 : 56) +: 8] = d[31:24];
		if (lb[0]) w[(a[2] ? 16 : 48) +: 8] = d[23:16];
		if (rb[1]) w[(a[2] ?  8 : 40) +: 8] = d[15:8];
		if (rb[0]) w[(a[2] ?  0 : 32) +: 8] = d[7:0];
		vref[a[19:3]] = w;
		tick(4);
		while (busy) tick(1);
		lwe = 0; rwe = 0;
	end
	else begin
		lrd = 1; rrd = 1; tick(4);
		while (busy) tick(1);
		tick(2); checks++;
		w = vref[a[19:3]];
		if ({ldout, rdout} !== (a[2] ? w[31:0] : w[63:32])) begin
			errors++; if (errors < 10) $display("FAIL read %h: %h, expected %h", a, {ldout, rdout}, a[2] ? w[31:0] : w[63:32]);
		end
		lrd = 0; rrd = 0;
	end
	lras = 0; rras = 0; tick(4);
endtask

// the cel engine's writes: a strobe every 4 clocks, one half or both, held off while busy is up at CE_F's edge
// in one line, LOADED: the line is in the buffers, so each write goes there too, and its words are read back
task automatic cel(input [8:0] r, input integer n, input bit loaded);
	reg b;
	reg [63:0] w;
	la = {r, 9'($urandom)};
	if (loaded) cpu(0, la, 0, 0, 0);
	ra = la; lras = 1; rras = 1; tick(4);
	repeat (n) begin
		la = ($urandom % 2) ? {r, 9'($urandom)} : la + 18'd1; la[19:11] = r;
		if (loaded) la[10:7] = ra[10:7];
		ra = la;
		{ldin, rdin} = $urandom;
		case ($urandom % 3) 0: lwe = 3; 1: rwe = 3; default: begin lwe = 3; rwe = 3; end endcase
		if ($urandom % 2) begin lwe &= 2'($urandom); rwe &= 2'($urandom); end
		w = vref[la[19:3]];
		if (lwe[1]) w[(la[2] ? 24 : 56) +: 8] = ldin[15:8];
		if (lwe[0]) w[(la[2] ? 16 : 48) +: 8] = ldin[7:0];
		if (rwe[1]) w[(la[2] ?  8 : 40) +: 8] = rdin[15:8];
		if (rwe[0]) w[(la[2] ?  0 : 32) +: 8] = rdin[7:0];
		vref[la[19:3]] = w;
		tick(2); lwe = 0; rwe = 0;
		tick(1); @(negedge clk); b = busy; tick(1);
		while (b) begin tick(3); @(negedge clk); b = busy; tick(1); end
	end
	while (busy) tick(1);
	lras = 0; rras = 0; tick(4);
	if (loaded) for (int i = 0; i < 32; i++) cpu(0, {ra[19:7], i[4:0]}, 0, 0, 0);
endtask

// a menu reset at a random clock of a transfer: ddr_ll, as the memory above, owes the rest of a cut write burst to nobody
task automatic cut(input [8:0] r);
	reg [31:0] v;
	integer n, kind;
	v = $urandom; kind = $urandom % 4;
	io_put(20'h00100, v); io_put(20'h00101, v ^ 32'h0000FFFF);
	la = {r, 9'($urandom)}; ra = la;
	case (kind)
		0: begin
			for (int i = 0; i < 256; i++) rowbuf[i] = {$urandom, $urandom};
			pos = 0; bla = {r, 9'd0}; bra = bla; blwr = 1; brwr = 1; tick(4); blwr = 0; brwr = 0;
			tick($urandom % 700);
		end
		1: begin bla = {r, 9'd0}; bra = bla; blrd = 1; brrd = 1; tick(2); blrd = 0; brrd = 0; tick($urandom % 300); end
		2: begin lras = 1; rras = 1; tick(4); lrd = 1; rrd = 1; tick(1 + $urandom % (($urandom % 2) ? 3 : 60)); end
		3: begin io_addr = 20'h00102; io_rd = 1; tick(2 + $urandom % 30); end
	endcase
	rst = 1; lras = 0; rras = 0; lrd = 0; rrd = 0; io_rd = 0; tick(3000);
	if (wleft != 0) begin errors++; $display("FAIL a reset left %0d beats of a write burst", wleft); end
	// the BIOS upload begins under the reset
	n = nwr;
	io_addr = 20'h00104; io_din = ~v; io_we = 4'hF; tick(4); io_we = 0;
	for (int i = 0; io_busy && i < 5000; i++) tick(1);
	tick(40); checks++;
	if (io_busy) begin errors++; $display("FAIL io_busy never falls after a reset"); $finish; end
	if (nwr != n + 1) begin errors++; $display("FAIL one BIOS word made %0d writes", nwr - n); end
	rst = 0; tick(4);
	io_get(20'h00104, ~v); io_get(20'h00100, v); io_get(20'h00101, v ^ 32'h0000FFFF);
	// the line a cut look-up named is not taken for loaded, and a row write has both halves (it also ends the cut row)
	if (kind != 0) cpu(0, {r, la[10:2]}, 0, 0, 0);
	row_write(r);
	row_get(r);
	cpu(0, {9'd100, 9'd0}, 0, 0, 0); cpu(0, {9'd101, 9'd0}, 0, 0, 0);
endtask
task automatic io_put(input [21:2] a, input [31:0] v);
	io_addr = a; io_din = v; io_we = 4'hF; tick(4); io_we = 0; while (io_busy) tick(1); tick(2);
endtask
task automatic io_get(input [21:2] a, input [31:0] v);
	io_addr = a; io_rd = 1; tick(4);
	for (int i = 0; io_busy && i < 5000; i++) tick(1);
	io_rd = 0; checks++;
	if (io_busy || io_dout !== v) begin errors++; $display("FAIL io %h after a reset: %h, expected %h", a, io_dout, v); end
	tick(2);
endtask

// a step that never ends: say so and stop
integer k = 0, k_old = 0, idle = 0;
always @(posedge clk) begin
	k_old <= k; idle <= (k != k_old) ? 0 : idle + 1;
	if (idle > 200000) begin $display("FAIL p3do_ddram: step %0d hangs, busy %b bbusy %b io_busy %b nvram_busy %b", k, busy, bbusy, io_busy, nv_busy); $finish; end
end

initial begin : main
	reg [8:0] r;
	reg [31:0] v;
	reg [19:2] a;
	for (int i = 0; i < 131072; i++) vref[i] = {32'(i) * 32'h9E3779B1, 32'(i) ^ 32'h5A5AA5A5};
	tick(20); rst = 0; tick(4);
	// a BIOS word during the calibration waits and is not lost
	io_addr = 20'h00004; io_din = 32'h12345678; io_we = 4'hC; tick(4);
	if (!io_busy) begin errors++; $display("FAIL io_busy is not up after 2 clk_sys"); end
	io_we = 0; while (io_busy) tick(1); tick(4);
	if (cal < CAL) begin errors++; $display("FAIL the BIOS word did not wait"); end
	for (k = 0; k < N; k++) begin
		r = 9'($urandom % 6);
		if (k % 8 == 7) cut(r);
		case ($urandom % 12)
			0: row_write(r);
			1: flash(r);
			2: row_get(r);
			3: begin
				io_addr = 20'($urandom % 64); v = $urandom; io_din = v; io_we = 4'hF; tick(4); io_we = 0; while (io_busy) tick(1);
				io_rd = 1; tick(4); while (io_busy) tick(1); io_rd = 0; checks++;
				if (io_dout !== v) begin errors++; $display("FAIL io %h: %h, expected %h", io_addr, io_dout, v); end
				tick(2);
				io_put(io_addr ^ 20'h1, ~v);   // the other half of the word, and back
				io_get(io_addr, ~v); io_get(io_addr ^ 20'h1, v); io_get(io_addr ^ 20'h1, ~v);
			end
			4: begin
				nv_addr = 14'($urandom % 64); v = $urandom; nv_din = v[15:0]; nv_wr = 1; tick(4); while (nv_busy) tick(1); nv_wr = 0; tick(2);
				nv_rd = 1; tick(4); while (nv_busy) tick(1); nv_rd = 0; checks++;
				if (nv_dout !== v[15:0]) begin errors++; $display("FAIL nvram %h: %h, expected %h", nv_addr, nv_dout, v[15:0]); end
				tick(2);
			end
			5: cel(r, 4 + $urandom % 30, 0);
			6: cel(r, 4 + $urandom % 30, 1);
			default: begin
				a = {r, 9'($urandom)};
				repeat (1 + $urandom % 6) begin
					cpu($urandom % 2 == 0, a, 2'($urandom), 2'($urandom), $urandom);
					if ($urandom % 2) a = {r, a[10:3], ~a[2]}; else a = {r, 9'($urandom)};
				end
			end
		endcase
		// a row write or a flash write leaves the two line buffers as they were (upstream too): load another line
		cpu(0, {9'd100, 9'($urandom % 2) << 5}, 0, 0, 0);
		cpu(0, {9'd101, 9'd0}, 0, 0, 0);
	end
	for (r = 0; r < 6; r++) row_get(r);
	$display("%s p3do_ddram, %s: %0d checks, %0d errors, %0d words taken under BUSY, %0d look-ups held, %0d beats of cut bursts",
		(errors == 0 && checks > N && (busy_data > 100 || LL != 0) && (N < 1000 || rburst > 0)) ? "PASS" : "FAIL", LL ? "ddr_ll" : "random BUSY", checks, errors, busy_data, holds, rburst);
	$finish;
end
always @(posedge clk) if (dut.vram_fw_hold) holds = holds + 1;
endmodule
