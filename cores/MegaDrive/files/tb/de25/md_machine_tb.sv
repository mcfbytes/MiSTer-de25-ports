// SPDX-License-Identifier: GPL-3.0-or-later
// The Mega Drive itself (rtl/nuked-md's md_board) with its RAMs and a cartridge whose data is garbage until a chosen clock,
// for tb/de25/md_machine.sh: the DE10 text with the DE10's RAM answers, or the DE25 text with md_ram_a5.sv and md_hold.sv.
`ifndef MISTER_DE25
module spram #(parameter AW = 8, DW = 256) (input clock, input [AW-1:0] address, input [DW-1:0] data, input wren,
	input [DW/8-1:0] byteena, output reg [DW-1:0] q);
reg [DW-1:0] m [0:2**AW-1]; integer i;
initial for (i = 0; i < 2**AW; i = i + 1) m[i] = 0;
always @(posedge clock) begin
	q <= m[address];
	if (wren) for (i = 0; i < DW/8; i = i + 1) if (byteena[i]) begin m[address][8*i +: 8] <= data[8*i +: 8]; q[8*i +: 8] <= data[8*i +: 8]; end
end
endmodule
`endif

module tb(input clk, input rst, input hold, input [7:0] lat_cpu, lat_dma, lat_z80, input jitter,
	output reg [2:0] ev, output [31:0] ev_ram, ev_vram, ev_z80, output stopped, output busy_bus, output reg [31:0] vram_clash,
	output reg rise, output reg [1:0] risecls);
reg [15:0] rom [0:65535];
initial $readmemh("rom.hex", rom);
wire [14:0] ra; wire [1:0] rb; wire [15:0] rd, rq; wire rw;
wire [12:0] za; wire [7:0] zd, zq; wire zw;
reg [14:0] rr = 0; always @(posedge clk) rr <= rr + 1'd1;
`ifdef MISTER_DE25
md_a5_lanes #(.AW(15), .WIDE_A(1)) ram_68k(.clk(clk), .addr_a(ra), .d_a(rd), .be_a(rb), .we_a(rw), .q_a(rq), .addr_b(rr), .d_b(16'd0), .we_b(rst), .q_b());
md_a5_tdp #(.AW(13), .DW(8)) ram_z80k(.clk(clk), .addr_a(za), .d_a(zd), .we_a(zw), .q_a(zq), .addr_b(rr[12:0]), .d_b(8'hC7), .we_b(rst), .q_b());
`else
reg [15:0] ram [0:32767]; reg [7:0] zram [0:8191]; reg [15:0] rq_r; reg [7:0] zq_r; assign rq = rq_r; assign zq = zq_r;
always @(posedge clk) begin
	rq_r <= ram[ra]; zq_r <= zw ? zd : zram[za];
	if (rw && rb[0]) begin ram[ra][7:0] <= rd[7:0]; rq_r[7:0] <= rd[7:0]; end
	if (rw && rb[1]) begin ram[ra][15:8] <= rd[15:8]; rq_r[15:8] <= rd[15:8]; end
	if (zw) zram[za] <= zd;
	if (rst) begin ram[rr] <= 0; zram[rr[12:0]] <= 8'hC7; end
end
`endif

wire VCLK, ZCLK, VCLK_next, ZCLK_next; reg vclk_en = 0, zclk_en = 0, vclk_r = 0, zclk_r = 0;
always @(posedge clk) begin
	if (VCLK & ~VCLK_next) vclk_en <= 1; if (ZCLK & ~ZCLK_next) zclk_en <= 1;
	vclk_r <= VCLK_next & vclk_en; zclk_r <= ZCLK_next & zclk_en;
end
wire cs, oe, lwr, uwr, dma, zack, res_z80; wire [15:0] cdw; reg [15:0] cd; wire [22:0] caddr;
wire [15:0] mdo; reg [15:0] mdi; wire [7:0] zdo; reg [7:0] zdi; always @(posedge clk) begin mdi <= mdo; zdi <= zdo; end
reg zreq = 0, req68 = 0, pause_req = 0;
wire hold_s;
// MegaDrive.sv's pause
always @(posedge clk) begin
	pause_req <= hold_s;
	if (pause_req & ~rst) begin zreq <= 1; if ((zack | res_z80) & ~dma) req68 <= 1; end
	else begin req68 <= 0; zreq <= 0; end
end
`ifdef MISTER_DE25
md_hold hld(.clk(clk), .hold(hold), .hold_s(hold_s), .md_reset(rst), .bus_req(req68), .cart_dma(dma), .cart_oe(oe), .cart_lwr(lwr),
	.cart_uwr(uwr), .stopped(stopped));
`else
assign hold_s = 0; assign stopped = 0;
`endif
assign busy_bus = oe | lwr | uwr | dma;
md_board b(.MCLK2(clk), .ext_reset(rst), .reset_button(1'b0), .ext_vres(1'b0), .ext_zres(1'b0), .ram_68k_address(ra), .ram_68k_byteena(rb), .ram_68k_data(rd),
	.ram_68k_wren(rw), .ram_68k_o(rq), .ram_z80_address(za), .ram_z80_data(zd), .ram_z80_wren(zw), .ram_z80_o(zq), .M3(1'b1), .cart_data(cd),
	.cart_data_en(oe & cs), .cart_address(caddr), .cart_cs(cs), .vdp_dma_oe_early(oe), .cart_lwr(lwr), .cart_uwr(uwr), .cart_time(),
	.cart_data_wr(cdw), .vdp_dma(dma), .cart_m3_pause(1'b0), .ext_dtack(1'b0), .pal(1'b0), .jap(1'b0), .tmss_enable(1'b0), .tmss_data(16'd0),
	.m68k_addr(), .m68k_bus_do(mdo), .m68k_di(mdi), .z80_bus_do(zdo), .z80_di(zdi), .ext_VCLK_o(VCLK), .ext_ZCLK_o(ZCLK), .ext_VCLK_next(VCLK_next),
	.ext_ZCLK_next(ZCLK_next), .ext_VCLK_i(vclk_r), .ext_VCLK_i_next(VCLK_next & vclk_en), .ext_ZCLK_i(zclk_r), .PA_i(7'h7f), .PB_i(7'h7f),
	.PC_i(7'h7f), .PA_d(), .PB_d(), .PC_d(), .vdp_cramdot_dis(1'b1), .ym2612_status_enable(1'b0), .dma_68k_req(req68), .dma_z80_req(zreq),
	.dma_z80_ack(zack), .res_z80(res_z80));

// a read's data: garbage until the given clock after the first with cart_oe up, by who is asking
reg rdo = 0; reg [7:0] cnt = 0, lat; reg [15:0] nxt, lf = 16'hACE1; reg busy = 0;
wire req = oe & cs, z80cls = ~b.BGACK & ~dma;
wire [7:0] L = dma ? lat_dma : z80cls ? lat_z80 : lat_cpu;
always @(posedge clk) begin
	rdo <= req; rise <= 0; lf <= {lf[14:0], lf[15] ^ lf[13] ^ lf[12] ^ lf[10]};
	if (req & ~rdo) begin
		rise <= 1; risecls <= dma ? 2'd1 : z80cls ? 2'd2 : 2'd0; nxt <= rom[caddr[15:0]]; cnt <= 1; busy <= 1;
		lat <= jitter ? 8'd9 + lf[7:0] % (L - 8'd8) : L; cd <= 16'hA5C3 ^ {caddr[7:0], caddr[7:0]};
	end
	else if (busy) begin cnt <= cnt + 1; if (cnt >= lat - 1) begin cd <= nxt; busy <= 0; end end
end

// what the machine did: writes to work RAM, to the Z80's RAM, to VRAM
reg rwo = 0, zwo = 0, vwo = 0; reg [31:0] e0, e1, e2; wire vw = b.vram1.wr;
always @(posedge clk) begin
	rwo <= rw; zwo <= zw; vwo <= vw; ev <= {vwo & ~vw, zw & ~zwo, rw & ~rwo} & {3{~rst}};
	e0 <= {1'b0, ra, rd}; e1 <= {11'd0, za, zd}; e2 <= {b.vram1.addr, 8'd0, b.vram1.RD_i};
end
assign ev_ram = e0; assign ev_z80 = e1; assign ev_vram = e2;
// the VRAM is read, or its row taken, in the clock after a write: the read is forwarded in vram.v, a row could not be
reg vwq = 0; initial vram_clash = 0;
always @(posedge clk) begin vwq <= vw; if (vwq && b.vram1.dt && !b.vram1.o_OE && b.vram1.OE) vram_clash <= vram_clash + 1; end
endmodule
