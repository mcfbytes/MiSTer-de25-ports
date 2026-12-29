// SPDX-License-Identifier: GPL-3.0-or-later
// Savestates and MSU-1 data against a slow DDR port (tb/de25/sgb_ddram.sh): savestates.sv, msu_data_store.sv and the ddram
// under test. The console side moves a byte every 8 clk_sys and never waits, as its DMA does. Every LONGN-th
// read, every LONGN-th write and the read of a load's ninth word take +long ns; the others take LAT ns. BUSY is high while 4 commands wait.
`timescale 1ps/1ps
module spram #(parameter A = 12, D = 8, parameter F = "") (input clock, input [A-1:0] address, input wren, input [D-1:0] data, output [D-1:0] q);
assign q = 0;
endmodule

module sgb_ddram_tb;
integer LONG = 0, LONGN = 40, LAT = 457, ROUNDS = 3;
localparam N = 4096, SLOT = 32'h3F80_0000, MSU = 32'h2060_0000;
initial begin
	void'($value$plusargs("long=%d", LONG)); void'($value$plusargs("longn=%d", LONGN)); void'($value$plusargs("lat=%d", LAT));
end
reg m = 0, s = 0;
always #5820 m = ~m;
initial begin #5820; forever begin s = 1; #23280 s = 0; #23280; end end

reg rst = 0, save = 0, load = 0, crd = 1, cwr = 1, f = 0;
reg [23:0] ca = 0; reg [7:0] di = 0;
wire [7:0] sdo, be; wire [63:0] dout, ddo; wire [21:3] addr; wire we, req, ack, busy;
wire [63:0] st_o; wire [9:0] st_a; wire st_w; wire [19:0] ga; wire [7:0] gd; wire [4:0] gw;
reg [63:0] st_i; reg [7:0] gq [0:4]; reg [63:0] gst [0:63]; reg [7:0] gr [0:4][0:8191];
savestates ss(.reset_n(rst), .clk(s), .save(save), .load(load), .slot(2'd0), .sysclkf_ce(f), .sysclkr_ce(1'b0), .romsel_n(1'b1),
	.ca(ca), .cpurd_n(crd), .cpuwr_n(cwr), .pa(8'h80), .pard_n(1'b1), .pawr_n(1'b1), .di(di), .ram_size(4'd0), .rom_type(8'd0),
	.rom_q(16'd0), .spc_di(8'd0), .ppu_di(8'd0), .bsram_di(8'd0), .ss_do(sdo), .ddr_di(dout), .ddr_do(ddo), .ddr_addr(addr),
	.ddr_we(we), .ddr_req(req), .ddr_ack(ack), .ddr_be(be), .ss_busy(busy), .save_sd(1'b1), .gb_cart_ram_size(8'd2),
	.gb_state_dout(st_o), .gb_state_adr(st_a), .gb_state_wren(st_w), .gb_state_load(), .gb_state_din(gst[st_a[5:0]]),
	.gb_ram_addr(ga), .gb_ram_data(gd), .gb_ram_wren(gw), .gb_ram_din_wram(gq[0]), .gb_ram_din_vram(gq[1]),
	.gb_ram_din_oram(gq[2]), .gb_ram_din_zram(gq[3]), .gb_ram_din_cram(gq[4]), .ext_addr(), .aram_sel(), .dsp_regs_sel(),
	.smp_regs_sel(), .bsram_sel(), .ss_do_ovr());
integer gi;
always @(posedge s) begin
	if (st_w) gst[st_a[5:0]] <= st_o;
	for (gi = 0; gi < 5; gi = gi + 1) begin
		if (gw[gi]) gr[gi][ga[12:0]] <= gd;
		gq[gi] <= gr[gi][ga[12:0]];
	end
end

reg rn = 0, rs = 0; reg [31:0] ra = 0; wire rsd, mreq, mack; wire [31:3] mad; wire [63:0] mq; wire [7:0] rdo;
msu_data_store ms(.clk_sys(s), .base_addr(MSU), .rd_next(rn), .rd_seek(rs), .rd_seek_done(rsd), .rd_addr(ra),
	.ram_addr(mad), .ram_req(mreq), .ram_ack(mack), .ram_din(mq), .rd_dout(rdo));

wire rd, wr; wire [7:0] bc, dbe; wire [28:0] da; wire [63:0] dd; reg [63:0] q = 0; reg v = 0; wire dbusy;
ddram d(.DDRAM_CLK(m), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(da), .DDRAM_DOUT(q), .DDRAM_DOUT_READY(v),
	.DDRAM_RD(rd), .DDRAM_DIN(dd), .DDRAM_BE(dbe), .DDRAM_WE(wr), .cache_rst(~rst),
	.rdaddr({10'b0011_1111_10, addr[21:3]}), .dout(dout), .rom_din(ddo), .rom_be(be), .rom_we(we), .rom_req(req), .rom_ack(ack),
`ifdef DE10_DDRAM
	.wraddr(31'd0), .din(16'd0), .we_req(1'b0), .we_ack(),
`else
	.idle(),
`endif
	.rdaddr2(mad), .dout2(mq), .rd_req2(mreq), .rd_ack2(mack));

// the DDR: one command after another, the write's bytes merged; memory not written holds a pattern of its address
reg [63:0] mem [int unsigned];
function [63:0] pat(input [28:0] a); pat = {a, 3'd7, a[15:0] * 16'd40503, a[15:0] ^ 16'hA55A}; endfunction
function [63:0] rdm(input [28:0] a); rdm = mem.exists(a) ? mem[a] : pat(a); endfunction
reg [109:0] cq [$]; integer nr = 0, nw = 0, maxb = 0, bl = 0;
reg [2:0] qn = 0;
assign dbusy = qn >= 4;
always @(posedge m) begin
	if (!dbusy && rd && wr) begin $display("FAIL read and write together"); $finish; end
	if (!dbusy && (rd | wr)) cq.push_back({wr, da, bc, dbe, dd});
	qn = cq.size();
	bl = (dbusy && (rd | wr)) ? bl + 1 : 0; if (bl > maxb) maxb = bl;
end
initial begin : ddr
	reg [109:0] c; reg [63:0] w; integer k, j;
	forever begin
		@(negedge m);
		if (cq.size() != 0) begin
			c = cq[0];
			if (c[109]) begin
				nw = nw + 1; #((nw % LONGN == 0 ? LONG : 100) * 1000);
				w = rdm(c[108:80]); for (j = 0; j < 8; j = j + 1) if (c[64 + j]) w[j*8 +: 8] = c[j*8 +: 8];
				mem[c[108:80]] = w; void'(cq.pop_front());
			end else begin
				nr = nr + 1; #((nr % LONGN == 0 || c[108:80] == (SLOT >> 3) + 9 ? LONG : LAT) * 1000); void'(cq.pop_front());
				for (k = 0; k < c[79:72]; k = k + 1) begin @(negedge m); q = rdm(c[108:80] + k); v = 1; end
				@(negedge m); v = 0;
			end
		end
	end
end

// one 8-clock bus cycle of the console, the strobe low for its last 6
task cyc(input [23:0] a, input w, input [7:0] wd, output [7:0] o);
	begin
		ca <= a; di <= wd; crd <= 1; cwr <= 1; @(posedge s); @(posedge s); if (w) cwr <= 0; else crd <= 0;
		repeat (5) @(posedge s); f <= 1; @(posedge s); o = sdo; f <= 0; crd <= 1; cwr <= 1;
	end
endtask
function [7:0] sb(input integer r, input integer n);
	case (n) 0: sb = "S"; 1: sb = "N"; 2: sb = "G"; 3: sb = "B"; default: sb = (n * 37) ^ (n >> 8) ^ (r * 91); endcase
endfunction
function [7:0] gb(input integer r, input integer i, input integer a); gb = (a * 29) ^ (a >> 8) ^ (i * 53) ^ (r * 17); endfunction
integer gsz [0:4] = '{8192, 8192, 160, 128, 8192};
integer r, n, i, w, e_msu = 0, e_sav = 0, e_snes = 0, e_gb = 0; reg [7:0] o; reg [63:0] x;
task msu(input [31:0] a, input integer len);
	begin
		ra <= a; @(posedge s); rs <= 1; repeat (3) @(posedge s);
		w = 0; while (!rsd && w < 20000) begin @(posedge s); w = w + 1; end
		rs <= 0;
		for (n = 0; n < len; n = n + 1) begin
			repeat (6) @(posedge s);
			x = rdm((MSU + a + n) >> 3); if (rdo !== x[((MSU + a + n) & 7) * 8 +: 8]) e_msu = e_msu + 1;
			rn <= 1; ra <= ra + 1; @(posedge s); rn <= 0; @(posedge s);
		end
	end
endtask
task fin; begin
	w = 0; while (ss.snes_state_end && w < 4000000) begin @(posedge s); w = w + 1; end
	if (w >= 4000000) begin $display("FAIL the Game Boy half never ends"); $finish; end
	repeat (200) @(posedge s); cyc(24'h008008, 0, 0, o); repeat (4000) @(posedge s);
end endtask
initial begin
	repeat (20) @(posedge s); rst <= 1; repeat (20) @(posedge s);
	for (r = 0; r < ROUNDS; r = r + 1) begin
		for (i = 0; i < 64; i = i + 1) gst[i] = {r[7:0], 24'hC0FFEE, i * 32'h01234567};
		for (i = 0; i < 5; i = i + 1) for (n = 0; n < 8192; n = n + 1) gr[i][n] = gb(r, i, n);
		// the save starts just behind an MSU read
		msu(32'h1000 * r + r, 2048);
		save <= 1; repeat (4) @(posedge s); save <= 0;
		cyc(24'h00FFEA, 0, 0, o); cyc(24'h00FFEB, 0, 0, o); cyc(24'hC06001, 1, 0, o);
		for (n = 0; n < N; n = n + 1) begin cyc(24'hC06000, 1, sb(r, n), o); end
		cyc(24'hC0600E, 1, 0, o); fin;
		for (n = 0; n < N; n = n + 1) begin x = rdm((SLOT + 8 + n) >> 3); if (x[(n & 7) * 8 +: 8] !== sb(r, n)) e_sav = e_sav + 1; end
		for (i = 0; i < 64; i = i + 1) if (rdm(((SLOT + 8 + N) >> 3) + i) !== {r[7:0], 24'hC0FFEE, i * 32'h01234567}) e_sav = e_sav + 8;
		x = rdm(SLOT >> 3); if (x[31:0] !== r + 1 || x[63:32] === 0) begin e_sav = e_sav + 1; $display("header %h", x); end
		// the load, into cleared memories
		for (i = 0; i < 64; i = i + 1) gst[i] = 0;
		for (i = 0; i < 5; i = i + 1) for (n = 0; n < 8192; n = n + 1) gr[i][n] = 8'hEE;
		load <= 1; repeat (4) @(posedge s); load <= 0;
		w = 0; while (!ss.load_ready && w < 20000) begin @(posedge s); w = w + 1; end
		cyc(24'h00FFEA, 0, 0, o); cyc(24'h00FFEB, 0, 0, o); cyc(24'hC06001, 1, 0, o);
		w = 0; do begin cyc(24'hC0600F, 0, 0, o); w = w + 1; end while (o[1] && w < 5000);
		for (n = 0; n < N; n = n + 1) begin cyc(24'hC06000, 0, 0, o); if (o !== sb(r, n)) e_snes = e_snes + 1; end
		cyc(24'hC0600E, 1, 0, o); fin;
		for (i = 0; i < 64; i = i + 1) if (gst[i] !== {r[7:0], 24'hC0FFEE, i * 32'h01234567}) e_gb = e_gb + 8;
		for (i = 0; i < 5; i = i + 1) for (n = 0; n < gsz[i]; n = n + 1) if (gr[i][n] !== gb(r, i, n)) e_gb = e_gb + 1;
	end
	$display("long %0d ns: %0d rounds, %0d reads, %0d writes, longest BUSY on a command %0d clocks; wrong bytes: save %0d, SNES load %0d, Game Boy load %0d, MSU %0d",
		LONG, ROUNDS, nr, nw, maxb, e_sav, e_snes, e_gb, e_msu);
	if (e_sav + e_snes + e_gb + e_msu == 0) $display("PASS"); else $display("FAIL");
	$finish;
end
initial begin #(64'd900_000_000_000); $display("FAIL timeout"); $finish; end
`ifdef DE10_DDRAM
initial begin d.rom_ack = 0; d.rd_ack2 = 0; d.we_ack = 0; d.cache_valid = 0; end
`endif
initial begin ss.ddr_req = 0; ms.ram_req = 0; ms.rd_seek_done = 0; end
endmodule
