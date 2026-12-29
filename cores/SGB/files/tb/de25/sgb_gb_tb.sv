// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/sgb_gb.sh's bench: gb.v as the DE10 builds it (A: RAMs on gated clocks, on a model of altsyncram) and as the
// DE25 does (B), one program, one clock enable: every output on every clk_sys, and what the CPU and the LCD read.
`timescale 1ns/1ps
`default_nettype none

// altsyncram as rtl/bram.vhd sets it up: two clocks, each port reads its own new data
module dpram_difclk_de10 #(parameter addr_width_a=8, data_width_a=8, addr_width_b=8, data_width_b=8, parameter mem_init_file=" ")
(
	input wire clock0, clock1,
	input wire [addr_width_a-1:0] address_a, input wire [data_width_a-1:0] data_a, input wire wren_a, output reg [data_width_a-1:0] q_a,
	input wire [addr_width_b-1:0] address_b, input wire [data_width_b-1:0] data_b, input wire wren_b, output reg [data_width_b-1:0] q_b
);
reg [data_width_a-1:0] mem [0:(1<<addr_width_a)-1];
integer i; initial begin for (i = 0; i < (1<<addr_width_a); i = i + 1) mem[i] = 0; q_a = 0; q_b = 0; end
always @(posedge clock0) if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end else q_a <= mem[address_a];
always @(posedge clock1) if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end else q_b <= mem[address_b];
endmodule
// the boot ROM's shape
module dpram_dif_de10 #(parameter addr_width_a=8, data_width_a=8, addr_width_b=8, data_width_b=8, parameter mem_init_file=" ")
(
	input wire clock,
	input wire [7:0] address_a, output reg [7:0] q_a,
	input wire [6:0] address_b, input wire [15:0] data_b, input wire wren_b
);
reg [7:0] mem [0:255];
always @(posedge clock) begin
	if (wren_b) begin mem[{address_b, 1'b0}] <= data_b[7:0]; mem[{address_b, 1'b1}] <= data_b[15:8]; end
	q_a <= mem[address_a];
end
endmodule

module sgb_gb_tb;
int unsigned FRAMES = 6, DIV2 = 0, SEED = 1;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, ce = 0, ce_n = 0, pol = 0;
// ICD2.v's enables: CEGen at twice the Game Boy's clock, even ones ce, odd ones ce_n
longint acc = 0, out2 = 0;
always @(posedge clk) begin
	automatic bit t = acc + out2 >= 21477270;
	acc <= t ? acc + out2 - 21477270 : acc + out2;
	ce <= t & ~pol; ce_n <= t & pol; if (t) pol <= ~pol;
end

reg [7:0] rom [0:32767], bt [0:255];
string romf, bootf;
reg bdl = 0, iow = 0; reg [24:0] ioa = 0; reg [15:0] iod = 0;
`define GB(M, P) \
	wire [14:0] P``ca; wire P``a15, P``rd, P``wr, P``ncs, P``crd, P``cwr, P``ck, P``lon, P``vs, P``sic, P``sco, P``sdo; \
	wire [7:0] P``di; reg [7:0] P``do0, P``do1; wire [15:0] P``al, P``ar; wire [14:0] P``ld; wire [1:0] P``lg, P``lm, P``p54; \
	always @(posedge clk) begin P``do0 <= rom[P``ca]; P``do1 <= P``do0; end \
	M P``gb (.reset(reset), .clk_sys(clk), .ce(ce), .ce_n(ce_n), .ce_2x(1'b0), .isGBC(1'b0), .isGBC_game(1'b0), .isSGB(1'b1), \
	.extra_spr_en(SEED[1]), .ext_bus_addr(P``ca), .ext_bus_a15(P``a15), .cart_rd(P``rd), .cart_wr(P``wr), .cart_do(P``do1), .cart_di(P``di), \
	.cart_oe(P``rd & ~P``a15), .cpu_rd(P``crd), .cpu_wr(P``cwr), .nCS(P``ncs), .PHI(), .sgb_boot_download(bdl), .ioctl_wr(iow), .ioctl_addr(ioa), \
	.ioctl_dout(iod), .audio_no_pops(1'b0), .audio_l(P``al), .audio_r(P``ar), .megaduck(1'b0), .lcd_clkena(P``ck), .lcd_data(P``ld), \
	.lcd_data_gb(P``lg), .lcd_mode(P``lm), .lcd_on(P``lon), .lcd_vsync(P``vs), .joy_p54(P``p54), .joy_din(4'hF), .speed(), .DMA_on(), \
	.gg_reset(1'b0), .gg_en(1'b0), .gg_code(129'd0), .gg_available(), .sc_int_clock2(P``sic), .serial_clk_in(1'b1), .serial_clk_out(P``sco), \
	.serial_data_in(1'b1), .serial_data_out(P``sdo), .SaveStateBus_Din(64'd0), .SaveStateBus_Adr(10'd0), .SaveStateBus_wren(1'b0), \
	.SaveStateBus_rst(), .SaveStateBus_load(1'b0), .SaveStateBus_Dout(), .Savestate_RAMAddr(20'd0), .Savestate_RAMRWrEn(4'd0), \
	.Savestate_RAMWriteData(8'd0), .Savestate_RAMReadData_WRAM(), .Savestate_RAMReadData_VRAM(), .Savestate_RAMReadData_ORAM(), .Savestate_RAMReadData_ZRAM());
`GB(gb_de10, a_)
`GB(gb, b_)

int unsigned bad = 0, badi = 0, frames = 0, pixels = 0, wr_w = 0, wr_v = 0, wr_h = 0, dma_n = 0, lit = 0, aud = 0; longint cyc = 0;
wire [88:0] ao = {a_ca, a_a15, a_rd, a_wr, a_ncs, a_crd, a_cwr, a_di, a_al, a_ar, a_ck, a_ck ? a_lg : 2'd0, a_lm, a_lon, a_vs, a_p54, a_sic, a_sco, a_sdo};
wire [88:0] bo = {b_ca, b_a15, b_rd, b_wr, b_ncs, b_crd, b_cwr, b_di, b_al, b_ar, b_ck, b_ck ? b_lg : 2'd0, b_lm, b_lon, b_vs, b_p54, b_sic, b_sco, b_sdo};
reg vs_d = 0; reg [15:0] al_d = 0;
always @(negedge clk) if (!reset) begin
	cyc++;
	if (ao !== bo) begin bad++; if (bad < 6) $display("DIFF outputs at %0d: %h | %h, pc side %h %h", cyc, ao, bo, a_gb.cpu_addr, b_gb.cpu_addr); end
	// what a register enabled by ce takes from the three RAMs and the bus (ce_n's one register, in video.v, reads no RAM)
	if (ce) if ({a_gb.vram_do, a_gb.wram_do, a_gb.zpram_do, a_gb.cpu_di, a_gb.ext_bus_di} !== {b_gb.vram_do, b_gb.wram_do, b_gb.zpram_do, b_gb.cpu_di, b_gb.ext_bus_di}) begin
		badi++; if (badi < 6) $display("DIFF read data at %0d (ce %b): vram %h %h wram %h %h hram %h %h di %h %h ext %h %h at %h", cyc, ce, a_gb.vram_do, b_gb.vram_do,
			a_gb.wram_do, b_gb.wram_do, a_gb.zpram_do, b_gb.zpram_do, a_gb.cpu_di, b_gb.cpu_di, a_gb.ext_bus_di, b_gb.ext_bus_di, a_gb.cpu_addr); end
	vs_d <= a_vs; if (a_vs & ~vs_d) frames++;
	if (a_ck) begin pixels++; if (a_lg != 0) lit++; end
	if (a_al != al_d) aud++; al_d <= a_al;
	if (ce) begin wr_w += a_gb.wram_wren; wr_v += a_gb.vram_wren; wr_h += a_gb.cpu_wr_zpram; dma_n += a_gb.dma_rd; end
end

initial begin
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("div=%d", DIV2)); void'($value$plusargs("seed=%d", SEED));
	void'($value$plusargs("rom=%s", romf)); void'($value$plusargs("boot=%s", bootf));
	$readmemh(romf, rom); $readmemh(bootf, bt);
	out2 = DIV2 == 0 ? 21477270/2 : DIV2 == 1 ? 20971520/2 : 21101890/2; // SGB1, SGB2 and SNES speeds
	repeat (SEED * 3 + 40) @(posedge clk);
	bdl <= 1;
	for (int i = 0; i < 128; i++) begin ioa <= i * 2; iod <= {bt[2*i+1], bt[2*i]}; iow <= 1; @(posedge clk); iow <= 0; repeat (5) @(posedge clk); end
	bdl <= 0; repeat (40) @(posedge clk);
	reset <= 0;
	while (frames < FRAMES && cyc < 400000 * (FRAMES + 4)) @(posedge clk);
	$display("%0d clk_sys, %0d frames, %0d pixels (%0d lit), sound moved %0d times; writes at ce: work %0d video %0d high %0d; DMA %0d ce", cyc, frames, pixels, lit, aud, wr_w, wr_v, wr_h, dma_n);
	$display("differences: outputs %0d, read data at ce %0d", bad, badi);
	if (bad == 0 && badi == 0 && frames >= FRAMES && lit > 1000 && aud > 100 && wr_v > 100 && wr_h > 100 && dma_n > 1000) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
`default_nettype wire
