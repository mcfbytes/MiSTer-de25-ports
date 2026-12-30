// SPDX-License-Identifier: GPL-3.0-or-later
// video_macross2 with its DE25 text (one write port on the sprite planes) in lockstep with the DE10's: all outputs on every clock, and
// after each pass, at a reset in the middle of one, and at the end every word of both planes. Tables and ROM data are a hash of the address.
module nmk16_plane_tb;
int unsigned SEED = 1, PASSES = 4, wrong = 0, clks = 0, drawn = 0, passes = 0, plane_lit = 0;
reg clk = 0; always #5 clk = !clk;
reg reset = 1, pow = 0, low = 0, flip = 0, trig = 0, lag1 = 0, vis = 0, mrdy = 0;
reg [8:0] rx = 0; reg [7:0] ry = 0;
function automatic [31:0] hash(input [31:0] a); reg [31:0] h; h = (a ^ SEED) * 32'h9E3779B1; h = (h ^ (h >> 15)) * 32'h85EBCA77; return h ^ (h >> 13); endfunction
// a sprite table of 8 words a slot: most slots visible, small, on the screen or across its edges
function automatic [15:0] table_(input [14:0] a); reg [31:0] h; h = hash({12'd0, passes[4:0], a});
	case (a[2:0]) 0: return {15'd0, h[3:0] != 0}; 1: return {3'd0, h[12], 2'd0, h[9:8], 2'd0, h[5:4], 2'd0, h[1:0]}; default: return h[15:0]; endcase
endfunction
wire [178:0] o25, o10;
wire [24:1] sa, sb; wire sr, sbr; reg sk = 0, sbk = 0; int sw = 0, sbw = 0;
wire [14:0] ma, bva; wire [10:0] tva, pa, spa; wire [7:0] sra;
reg [15:0] md, bvd, tvd, pd, spd; reg [31:0] sd, sbd; wire [31:0] hs = hash({8'd1, sa}), hb = hash({8'd1, sb});
always @(posedge clk) begin
	md <= table_(ma - 15'h4000); bvd <= hash({17'd2, bva}); tvd <= hash({21'd3, tva}); pd <= hash({21'd4, pa}); spd <= hash({21'd4, spa}); mrdy <= $urandom % 3 != 0;
	if (sr != sk) begin sw <= sw + 1; if (sw > 6 + $urandom % 12) begin sk <= sr; sd <= hs; sw <= 0; end end
	if (sbr != sbk) begin sbw <= sbw + 1; if (sbw > 4 + $urandom % 8) begin sbk <= sbr; sbd <= hb; sbw <= 0; end end
	if (reset) begin sk <= 0; sbk <= 0; sw <= 0; sbw <= 0; end
	rx <= rx + 1'd1; if (rx == 9'd400) begin rx <= 0; ry <= ry + 1'd1; end
end
`define PORTS(O) .clk_sys(clk), .reset(reset), .lowres(low), .tall240(1'b0), .flip_screen(1'b0), .raster_scroll(1'b0), .cfg_rt(1'b0), .bga_pal_base_i(11'd0), \
	.bgb_pal_base_i(11'd0), .spr_pal_base_i(11'd0), .tx_pal_base_i(11'd0), .bga_code_mask_i(14'h3FFF), .bgb_code_mask_i(14'h3FFF), .spr_units_i(18'h8000), \
	.sprdma_word_base(15'h4000), .nmk214_en(1'b0), .spr_swap(1'b0), .tx_bg_mode(1'b0), .tx_yscroll(8'd0), .tx_bank_off(24'd0), .spr_flip_en(flip), .spr_lag1(lag1), \
	.vis_start(vis), .bg2_en(1'b0), .bga_rom2(1'b0), .bgb_rom2(1'b0), .base_word_bgtile_b(23'd0), .bgvram_b_addr(), .bgvram_b_data(16'd0), .bgb_xscroll(16'd0), \
	.bgb_yscroll(16'd0), .game_powerins(pow), .tile_lsb(1'b0), .bg_8bpp(1'b0), .bg_code_mod12k(1'b0), .tx_xscroll(9'd0), .tx_off(1'b0), .spr_off(1'b0), \
	.gfx_swap34(1'b0), .spr_bitrev(1'b0), .base_word_fgtile(23'h000000), .base_word_bgtile(23'h100000), .base_word_sprites(23'h200000), \
	.sd_wrl(), .sd_wrh(), .sd_din(), .sd_dout(sa[1] ? sd[31:16] : sd[15:0]), .sd_dout_pair(sd), .sd_ack(sk), .sd_b_dout(sb[1] ? sbd[31:16] : sbd[15:0]), \
	.sd_b_dout_pair(sbd), .sd_b_ack(sbk), .txc_addr(), .txc_req(), .txc_busy(1'b0), .txc_valid(1'b0), .txc_dout(16'd0), .txc_dout_pair(32'd0), \
	.sprite_dma_trigger(trig), .bgvram_data(bvd), .tilerambank(2'd0), .txvram_data(tvd), .palette_data(pd), .spr_palette_data(spd), .mainram_data(md), \
	.mainram_ready(mrdy), .bg_xscroll(16'd37), .bg_yscroll(16'd11), .bg_bank(8'd0), .scrollram_0(16'd0), .scrollramy_0(16'd0), .scrollram_row(16'd0), \
	.scrollramy_row(16'd0), .nmk214_cfg_we(1'b0), .nmk214_cfg_data(8'd0), .rd_x(rx), .rd_y(ry), \
	.sd_addr(O[178:155]), .sd_req(O[154]), .sd_b_addr(O[153:130]), .sd_b_req(O[129]), .sprite_dma_busy(O[128]), .bgvram_addr(O[127:113]), .txvram_addr(O[112:102]), \
	.palette_addr(O[101:91]), .spr_palette_addr(O[90:80]), .mainram_addr(O[79:65]), .scroll_row_addr(O[64:57]), .rd_rgb(O[56:33])
assign o25[32:0] = 0, o10[32:0] = 0;
video_macross2      #(.HW_ROMS(1), .SPR_COLOUR_BITS(5)) d25(`PORTS(o25));
video_macross2_de10 #(.HW_ROMS(1), .SPR_COLOUR_BITS(5)) d10(`PORTS(o10));
assign {sa, sr, sb, sbr} = o10[178:129], bva = o10[127:113], tva = o10[112:102], pa = o10[101:91], spa = o10[90:80], ma = o10[79:65], sra = o10[64:57];
always @(negedge clk) begin
	clks++;
	if (o25 !== o10) begin wrong++; if (wrong < 5) $display("FAIL outputs differ at clock %0d: %h %h", clks, o25, o10); end
	if (d10.state == 5'd8 && d10.sprites_ready) drawn++;
	if (wrong > 100 || clks > 6000000) begin $display("FAIL: nmk16_plane"); $finish; end
end
task planes(input string s); int bad = 0;
	for (int i = 0; i < 172032; i++) begin if (d25.sprite_plane[i] !== d10.sprite_plane[i]) bad++; if (d10.sprite_plane[i][3:0] != 15) plane_lit++; end
	if (bad != 0) begin wrong++; $display("FAIL %s: %0d words of the planes differ", s, bad); end
endtask
task start; @(posedge clk) trig <= 1; @(posedge clk) trig <= 0; repeat (300) @(posedge clk); vis <= 1; @(posedge clk) vis <= 0; endtask
initial begin
	void'($value$plusargs("seed=%d", SEED)); void'($urandom(SEED)); void'($value$plusargs("passes=%d", PASSES));
	pow = SEED[0]; low = SEED[1]; flip = SEED[2]; lag1 = SEED[3];
	repeat (50) @(posedge clk); reset <= 0;
	repeat (172100) @(posedge clk);
	planes("after the reset"); if (plane_lit != 0) begin wrong++; $display("FAIL the planes are not clear"); end
	for (int p = 0; p < PASSES; p++) begin
		start; repeat (20000) @(posedge clk); wait (!d10.snap_active); repeat (4) @(posedge clk); wait (d10.state == 5'd2); repeat (4) @(posedge clk); passes++;
		planes("after a pass");
	end
	start; repeat (20000) @(posedge clk); wait (d10.state == 5'd8); repeat (3000) @(posedge clk);
	do @(posedge clk); while (!(d10.state == 5'd8 && d10.sprites_ready && d10.s_px == 2)); reset <= 1; repeat (5) @(posedge clk); planes("a reset while it draws");
	reset <= 0; repeat (172100) @(posedge clk); start; repeat (20000) @(posedge clk); wait (d10.state == 5'd8); repeat (5000) @(posedge clk); planes("the pass after it");
	if (drawn < 20000 || plane_lit < 20000) begin wrong++; $display("FAIL the bench draws too little"); end
	$display("END %0d clocks, %0d passes, %0d sprite pixels looked at, %0d lit words compared", clks, passes, drawn, plane_lit);
	$display("%s: nmk16_plane", wrong == 0 ? "PASS" : "FAIL"); $finish;
end
endmodule
