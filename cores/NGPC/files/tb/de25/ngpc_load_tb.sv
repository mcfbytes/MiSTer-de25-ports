// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ngpc_load.sh: a cartridge download as this board makes it: the OCRAM download player at the build's gap, hps_io,
// ngp_cart_rom, the shadow fanout, then the SDRAM chip model and a DDR port with random BUSY. NGPC.sv's own wiring.
`timescale 1ps/1ps
module ngpc_load_tb;
parameter integer GAP = 5, WORDS = 1502, CART = 4096, SEED = 1, FRAME = 100, DDR_BUSY = 3;
localparam integer T = 10172;
reg clk_ram = 0, clk_sys = 0;
wire clk_ph;
initial forever begin #(T/2) clk_ram = 1; #(T/2) clk_ram = 0; end
always @(posedge clk_ram) clk_sys = ~clk_sys;
assign #(T/2) clk_ph = clk_ram;
integer s = SEED, i, k, wrong = 0, accepted = 0, strobes = 0, waits = 0;
reg reset = 1;

// the player, fed as fio_tb's ideal source feeds it: the next entry in the cycle after the answer
reg         w_v = 0, w_head = 0;
reg  [31:0] w_d = 0;
wire        a_go, rest, own, hold, strobe, io_wait;
wire  [3:0] sel;
wire [15:0] din;
hps_ocram_fplay #(.GAP(GAP[2:0])) player(.clk_sys(clk_sys), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(rest), .l_dout(16'd0), .l_busy(1'b0), .l_wait(io_wait), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));

wire [383:0] bus;
assign bus[31:16] = din;
assign bus[33] = strobe;
assign bus[34] = sel[0];
assign bus[35] = sel[1];
assign bus[45:38] = 0;
assign bus[94:46] = 0;
assign io_wait = bus[37];
wire        dl, wr, cwait;
wire [15:0] ix, dout;
wire [26:0] addr;
hps_io #(.CONF_STR("NGPC;;"), .WIDE(1)) io(.clk_sys(clk_sys), .HPS_BUS(bus), .sd_rd(1'b0), .sd_wr(1'b0), .ioctl_wait(cwait),
	.ioctl_din(16'd0), .ioctl_download(dl), .ioctl_index(ix), .ioctl_wr(wr), .ioctl_addr(addr), .ioctl_dout(dout));

wire        lq, lr, ld, vq, vr, vd, cfg, ready, cdl, start;
wire [24:0] la, va, bytes;
wire [15:0] lw, vw;
wire [31:0] crc, pcrc;
wire [27:1] sa, da;
wire [63:0] sd, dd;
wire        sq, sn, srdy, dq, dn, drdy;
wire  [7:0] sb, db;
ngp_cart_rom rom(.clk_sys(clk_sys), .reset_i(reset), .ioctl_download_i(dl && ix[5:0] == 1), .ioctl_wr_i(wr), .ioctl_addr_i(addr),
	.ioctl_dout_i(dout), .ioctl_index_i(ix), .ioctl_wait_o(cwait), .load_req_o(lq), .load_addr_o(la), .load_data_o(lw),
	.load_ready_i(lr), .load_done_i(ld), .image_bytes_o(bytes), .image_crc32_o(crc), .config_load_o(cfg), .cart_bytes_i(CART[24:0]),
	.header_valid_o(), .header_catalog_o(), .header_subcatalog_o(), .header_title_o(), .cart_download_o(cdl),
	.cart_download_start_o(start), .cart_ready_o(ready));
ngp_cart_shadow_loader shadow(.clk(clk_sys), .reset(reset), .load_req_i(lq), .load_addr_i(la), .load_data_i(lw), .identity_reset_i(start),
	.load_ready_o(lr), .load_done_o(ld), .pristine_crc32_o(pcrc), .live_req_o(vq), .live_addr_o(va), .live_data_o(vw),
	.live_ready_i(vr), .live_done_i(vd), .ddr_addr_o(sa), .ddr_din_o(sd), .ddr_req_o(sq), .ddr_rnw_o(sn), .ddr_be_o(sb), .ddr_ready_i(srdy));
ngp_ddr_ch2_arbiter arb(.clk(clk_sys), .reset(reset), .loader_prefer_i(cdl), .loader_addr_i(sa), .loader_din_i(sd), .loader_req_i(sq),
	.loader_rnw_i(sn), .loader_be_i(sb), .loader_dout_o(), .loader_ready_o(srdy), .overlay_addr_i(27'd0), .overlay_din_i(64'd0),
	.overlay_req_i(1'b0), .overlay_rnw_i(1'b1), .overlay_be_i(8'd0), .overlay_dout_o(), .overlay_ready_o(), .ddr_addr_o(da), .ddr_din_o(dd),
	.ddr_req_o(dq), .ddr_rnw_o(dn), .ddr_be_o(db), .ddr_dout_i(64'd0), .ddr_ready_i(drdy));
reg         busy = 0;
wire [28:0] ra;
wire [63:0] rd;
wire  [7:0] rb;
wire        rwe, rrd;
ddram ddr(.DDRAM_CLK(clk_sys), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(), .DDRAM_ADDR(ra), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
	.DDRAM_RD(rrd), .DDRAM_DIN(rd), .DDRAM_BE(rb), .DDRAM_WE(rwe), .ch1_addr(27'd0), .ch1_dout(), .ch1_din(64'd0), .ch1_req(1'b0),
	.ch1_rnw(1'b1), .ch1_be(8'd0), .ch1_ready(), .ch2_addr(da), .ch2_dout(), .ch2_din(dd), .ch2_req(dq), .ch2_rnw(dn), .ch2_be(db),
	.ch2_ready(drdy));
reg [7:0] dmem [0:CART-1];
always @(posedge clk_sys) begin
	busy <= DDR_BUSY != 0 && ($random(s) & DDR_BUSY) != 0;
	if (rwe && !busy) begin
		if (ra[28:19] != 10'h0C0) begin wrong = wrong + 1; $display("FAIL DDR address %h", ra); end
		for (k = 0; k < 8; k = k + 1) if (rb[k]) dmem[{ra[18:0], 3'd0} + k] = rd[k*8 +: 8];
	end
	if (rrd) begin wrong = wrong + 1; $display("FAIL a DDR read in a download"); end
end

wire [15:0] pq, po;
wire [12:0] pa;
wire  [1:0] pb;
wire        cs, we, ras, cas, cke, ck, oe;
assign pq = oe ? po : 16'hzzzz;
ngp_cart_sdram #(.CLK_FREQ_HZ(98304000)) dut(.clk_sys(clk_sys), .clk_ram(clk_ram), .clk_ph(clk_ph), .reset_i(reset), .mem_req_i(1'b0),
	.mem_we_i(1'b0), .mem_addr_i(25'd0), .mem_wdata_i(16'd0), .mem_be_i(2'd0), .mem_lane_i(1'b0), .mem_tag_i(1'b0), .mem_flash_i(1'b0),
	.mem_rdata_o(), .mem_rvalid_o(), .mem_done_o(), .load_req_i(vq), .load_addr_i(va), .load_data_i(vw), .load_ready_o(vr), .load_done_o(vd),
	.bg_req_i(1'b0), .bg_we_i(1'b0), .bg_addr_i(25'd0), .bg_wdata_i(16'd0), .bg_be_i(2'd0), .bg_ready_o(), .bg_done_o(), .bg_rdata_o(),
	.SDRAM_DQ(pq), .SDRAM_A(pa), .SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_BA(pb), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras),
	.SDRAM_nCAS(cas), .SDRAM_CKE(cke), .SDRAM_CLK(ck));
ngpc_sdram_model chip(.clk(ck), .cke(cke), .cs_n(cs), .ras_n(ras), .cas_n(cas), .we_n(we), .ba(pb), .a(pa), .dqm(pa[12:11]),
	.dq_i(pq), .dq_i_oe(dut.u_sdram.u_core.dq_oe_q), .dq_o(po), .dq_o_oe(oe));

always @(posedge clk_sys) if (!reset) begin
	if (wr) strobes = strobes + 1;
	if (lq && dl) accepted = accepted + 1;
	if (cwait) waits = waits + 1;
	if (wr && !lq) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL word at %h was dropped", addr); end
end

reg [15:0] img [0:WORDS-1];
reg [31:0] want = 32'hFFFFFFFF;
task entry(input head, input [31:0] d); begin
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk_sys); w_v <= 0; @(posedge clk_sys);
	k = 0; while (!a_go) begin @(posedge clk_sys); k = k + 1; if (k > 60000) begin $display("FAIL the player stands still"); $finish; end end
end endtask
// one link frame on the fpga select: CMD and N words, two a ring word
reg [15:0] fw [0:FRAME];
task frame(input integer n); integer j; begin
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (j = 0; j < n; j = j + 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
end endtask
integer p, n, b;
initial begin
	for (i = 0; i < CART; i = i + 1) dmem[i] = 8'hxx;
	for (i = 0; i < WORDS; i = i + 1) begin
		img[i] = $random(s); want = want ^ {16'd0, img[i]};
		for (b = 0; b < 16; b = b + 1) want = want[0] ? (want >> 1) ^ 32'hEDB88320 : want >> 1;
	end
	repeat (20) @(posedge clk_sys);
	reset <= 0; repeat (20) @(posedge clk_sys);
	fw[0] = 16'h55; fw[1] = 16'h0041; frame(2);                       // index: F1, second extension
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (p = 0; p < WORDS; p = p + n) begin
		n = (WORDS - p > FRAME) ? FRAME : WORDS - p;
		fw[0] = 16'h54; for (i = 0; i < n; i = i + 1) fw[i+1] = img[p+i];
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (20) @(posedge clk_sys);
	k = 0; while (!ready && k < 400000) begin @(posedge clk_sys); k = k + 1; end
	if (!ready) begin wrong = wrong + 1; $display("FAIL cart_ready never rose"); end
	// cart_ready rises with the tail's last word still on its way, on the DE10 too (de25/NOTES.md, "Upstream bugs")
	k = 0; while ((rom.load_pending_q || rwe) && k < 5000) begin @(posedge clk_sys); k = k + 1; end
	repeat (4) @(posedge clk_sys);
	$display("the last tail word landed %0d clk_sys after cart_ready", k);
	if (bytes != WORDS * 2) begin wrong = wrong + 1; $display("FAIL image bytes %0d", bytes); end
	if (crc !== ~want) begin wrong = wrong + 1; $display("FAIL image CRC %h, not %h", crc, ~want); end
	for (i = 0; i < CART / 2; i = i + 1) begin
		if (chip.mem[i] !== (i < WORDS ? img[i] : 16'hFFFF)) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL SDRAM word %h is %h", i, chip.mem[i]); end
		if ({dmem[i*2+1], dmem[i*2]} !== (i < WORDS ? img[i] : 16'hFFFF)) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL DDR word %h", i); end
	end
	if (wrong + chip.errors == 0 && strobes == WORDS && accepted == WORDS && waits > WORDS)
		$display("PASS ngpc_load gap %0d seed %0d: %0d words, %0d clk_sys of wait", GAP, SEED, WORDS, waits);
	else $display("FAIL ngpc_load gap %0d seed %0d: %0d wrong, %0d chip errors, %0d strobes, %0d taken", GAP, SEED, wrong, chip.errors, strobes, accepted);
	$finish;
end
endmodule
