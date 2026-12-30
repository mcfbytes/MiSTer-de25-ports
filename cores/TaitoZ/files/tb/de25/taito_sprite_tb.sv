// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/taitoz_sprites.sh: rtl/sprite_draw.sv (DUT) on a DDR port that answers a read's first word RL clocks after it is taken, GAP
// clocks after the read before it, and takes further reads meanwhile (up to 8, as ddr_ll). The picture's line reads run beside it.
// MODE 0: the clocks of a full list. MODE 1: random sprites; the hash of the frame buffer is printed for the comparison of two texts.
`timescale 1ns/1ps
import system_consts::*;
`ifndef DUT
`define DUT sprite_draw
`endif
module taito_sprite_tb;
reg clk = 0; always #9 clk = ~clk;
reg reset = 1, valid = 0; reg [63:0] data = 0; wire idle; reg [6:0] lines = 0; reg clear = 1;
reg ce_pixel = 0; reg [2:0] div = 0; reg [8:0] hcnt = 0, vcnt = 0;
always @(posedge clk) begin
	div <= div + 1; ce_pixel <= div == 7;
	if (ce_pixel) begin hcnt <= hcnt == 423 ? 9'd0 : hcnt + 9'd1; if (hcnt == 423) vcnt <= vcnt == 261 ? 9'd0 : vcnt + 9'd1; end
end
ddr_if ddr(); ssbus_if ss();
initial begin ss.select = 0; ss.query = 0; ss.read = 0; ss.write = 0; ss.addr = 0; ss.data = 0; end
`DUT #(.SS_IDX(1)) dut(.clk(clk), .ce_pixel(ce_pixel), .reset(reset), .sprite_valid(valid), .sprite_data(data), .sprite_lines(lines),
	.draw_buffer(1'b0), .clear(clear), .y_offset(5'd0), .rom_4m(1'b1), .idle(idle), .hcnt(hcnt), .vcnt(vcnt), .color(), .behind(), .ddr(ddr), .ssbus(ss));

// MODE 0: 8 pixels drawn and 8 moved for each slice, the last LN positions step through all 64 source lines, every pixel set.
// MODE 1: graphics and map are a hash of the address; the zoom ROMs hold 0 to 8 a slice and any source line
int ln = 64, mode = 0;
function [7:0] src(input int p);
	src = p < 64 - ln ? 8'd0 : 8'((p - (64 - ln)) * 64 / ln);
endfunction
function [63:0] mix(input [28:0] w);
	mix = {35'd0, w} * 64'h9E3779B97F4A7C15; mix = mix ^ (mix >> 29); mix = mix * 64'hBF58476D1CE4E5B9; mix = mix ^ (mix >> 32);
endfunction
function [63:0] value(input [28:0] w);
	reg [31:0] off; reg [63:0] m; int k;
	begin
		off = {w, 3'd0} - OBJ_ZOOM_DDR_BASE; m = mix(w);
		if (off[31:19] != 0) value = mode == 0 ? 64'hffffffffffffffff : m;     // graphics and map
		else if (off[18:16] == 0) begin
			for (k = 0; k < 8; k = k + 1) value[k * 8 +: 8] = mode == 0 ? src({off[5:3], 3'(k)}) : m[k * 8 +: 3] == 0 ? 8'hff : {2'd0, off[5:3], 3'(k)} ^ {5'd0, m[k * 8 +: 3]};
		end else for (k = 0; k < 8; k = k + 1)
			value[k * 8 +: 8] = mode == 0 ? (off[10] ? 8'd0 : 8'd8) : {4'd0, m[k * 8 +: 4] > 8 ? 4'd8 - {1'b0, m[k * 8 +: 3]} : m[k * 8 +: 4]};
	end
endfunction

int rl = 9, wg = 0, gap = 0, n = 200, wbusy = 0, now = 0, qw = 0, qr = 0, beatn = 0, ready_at = 0, bad = 0, wleft = 0;
reg [28:0] q_a [0:7]; reg [7:0] q_n [0:7]; int q_t [0:7];
reg [28:0] wa; reg [63:0] fb [0:65535];
always_comb ddr.busy = (wbusy != 0 || (ddr.read && qw - qr >= 8) || (ddr.write && wleft == 0 && qw != qr)) && (ddr.read || ddr.write);
initial begin ddr.rdata_ready = 0; ddr.rdata = 0; end
wire [31:0] fbo = {wleft != 0 ? wa : ddr.addr[31:3], 3'd0} - OBJ_FB_DDR_BASE;
always @(posedge clk) begin
	now = now + 1; ddr.rdata_ready <= 0;
	if (wbusy != 0) wbusy <= wbusy - 1;
	if (qw != qr && now >= q_t[qr & 7] && now >= ready_at) begin
		ddr.rdata <= value(q_a[qr & 7] + 29'(beatn)); ddr.rdata_ready <= 1; beatn = beatn + 1;
		if (beatn == q_n[qr & 7]) begin beatn = 0; qr = qr + 1; ready_at = now + 1 + gap; end
	end
	if (ddr.read && !ddr.busy) begin
		q_a[qw & 7] = ddr.addr[31:3]; q_n[qw & 7] = ddr.burstcnt; q_t[qw & 7] = now + rl; qw = qw + 1;
	end else if (ddr.write && !ddr.busy) begin
		if (fbo[31:19] != 0) bad = bad + 1;
		for (int b = 0; b < 8; b = b + 1) if (ddr.byteenable[b]) fb[fbo[18:3]][b * 8 +: 8] <= ddr.wdata[b * 8 +: 8];
		if (wleft == 0) begin wa = ddr.addr[31:3]; wleft = ddr.burstcnt; end
		wa = wa + 1; wleft = wleft - 1; wbusy <= wg;
	end
end

int i, cyc = 0, t0, wrote = 0, s; reg [63:0] h;
always @(posedge clk) begin cyc = cyc + 1; if (dut.state == 12 && dut.any_word) wrote = wrote + 1; end
initial begin
	void'($value$plusargs("RL=%d", rl)); void'($value$plusargs("WG=%d", wg)); void'($value$plusargs("N=%d", n)); void'($value$plusargs("LN=%d", ln));
	void'($value$plusargs("GAP=%d", gap)); void'($value$plusargs("MODE=%d", mode)); s = 1;
	repeat (20) @(posedge clk); reset <= 0;
	repeat (100) @(posedge clk); while (!idle) @(posedge clk);
	t0 = cyc; wrote = 0; if (mode != 0) clear <= 0;
	for (i = 0; i < n; i = i + 1) begin
		@(posedge clk); valid <= 1;
		data <= {3'd0, 13'(i), 1'b0, 1'b0, 5'd0, 9'(16 + (i & 7) * 32), 1'b0, 8'd5, 7'd0, 7'd0, 9'd100}; lines <= 7'(ln);
		if (mode != 0) begin data <= {$random(s), $random(s)}; lines <= 7'(4 + ($random(s) & 63)); end
	end
	@(posedge clk); valid <= 0; repeat (4) @(posedge clk);
	while (!idle) @(posedge clk);
	h = 0; for (i = 0; i < 65536; i = i + 1) h = (h ^ fb[i]) * 64'h100000001B3 + 64'd1;
	$display("SPRITES read %0d gap %0d write %0d: %0d sprites of %0d lines, %0d clocks in all, %0d each, %0d line writes", rl, gap, wg, n, ln, cyc - t0, (cyc - t0) / n, wrote);
	$display("HASH %h %0d", h, wrote);
	if (bad != 0) $display("FAIL taito_sprite: %0d writes outside the frame buffers", bad);
	else if (mode != 0 ? wrote > n : wrote >= n * (ln - 4)) $display("PASS taito_sprite"); else $display("FAIL taito_sprite: the sprites were not drawn");
	$finish;
end
initial begin #(64'd400000000); $display("FAIL taito_sprite: time out, idle %0d state %0d", idle, dut.state); $finish; end
endmodule
