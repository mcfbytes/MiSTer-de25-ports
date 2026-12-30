// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/heavyunit_rotate.sh: the framebuffer wrapper, the rotation and the DDR owner at the game's pixel rate, with one long stall of the DDR in
// each frame, every frame at another place. Each pixel carries its x, y and frame: it must come once, at its own place, in its frame's buffer.
`timescale 1ps/1ps
module heavyunit_rotate_tb;
localparam int HT = 384, VT = 270, FRAMES = 6;
reg clk = 0; always #10417 clk = ~clk;
int ROT = 0, STALL = 0, FIRST = 0, wrong = 0, words = 0, missing = 0, twice = 0;
reg reset = 1; reg [2:0] div = 0; int h = 0, v = VT - 3, f = 0, vb60 = 0; reg fbv = 0;
wire ce = div == 7, vb = v < 16 || v >= 240, de = h < 256 && !vb;
wire [23:0] rgb = {8'(h), 8'(v - 16), 8'(f)};
always @(posedge clk) begin
	div <= div + 3'd1; vb60 <= vb60 == 799999 ? 0 : vb60 + 1; fbv <= vb60 < 30000;
	if (ce) begin h <= h + 1; if (h == HT - 1) begin h <= 0; v <= v + 1; if (v == VT - 1) begin v <= 0; f <= f + 1; end end end
end
task automatic fail(input string w); wrong++; if (wrong < 6) $display("  %s at frame %0d, line %0d, pixel %0d", w, f, v - 16, h); endtask

wire [28:0] wa, ra; wire [63:0] wd, rd; wire [7:0] wb, rb; wire we, rwe, pause, drained, quiet, meta, err, fben; reg busy = 0;
wire donor_busy;
heavyunit_reference_framebuffer fb(.clk, .reset, .enable(1'b1), .orientation_generation(2'd1), .writes_drained(drained && !we && !rwe), .linearize_flip(ROT == 2), .rotation(2'(ROT)),
	.pixel_ce(ce), .pixel_de(de), .pixel_vblank(vb), .pixel_x(8'(h)), .pixel_rgb(rgb), .fb_vblank(fbv), .fb_low_latency(1'b0), .ddram_busy(donor_busy), .producer_quiescent(quiet),
	.metadata_error(meta), .fb_enable(fben), .video_rotated(), .fb_format(), .fb_width(), .fb_height(), .fb_base(), .fb_stride(), .write_burstcount(), .write_byteenable(wb),
	.write_address(wa), .write_data(wd), .write_valid(we), .reference_ce(), .reference_de(), .reference_vs());
heavyunit_ddr_owner owner(.clk, .reset, .load_claim(1'b0), .rotation_quiescent(quiet), .load_grant(), .rotation_pause(pause), .drained, .load_rd(1'b0), .load_addr(29'd0), .load_burstcnt(8'd0),
	.load_busy(), .load_data_ready(), .load_data(), .rotate_we(we), .rotate_addr(wa), .rotate_data(wd), .rotate_be(wb), .rotate_busy(donor_busy), .ram_busy(busy), .ram_data_ready(1'b0),
	.ram_data(64'd0), .ram_rd(), .ram_we(rwe), .ram_addr(ra), .ram_burstcnt(), .ram_be(rb), .ram_writedata(rd), .protocol_error(err), .queued_writes(), .accepted_writes(), .accepted_reads(), .queue_level());

// the DDR: busy one clock in four, and the stall once a frame
int left = 0, n = 0, at_line, at_pixel;
always_comb case ((f + 6 - FIRST) % 6)
	0: begin at_line = 0; at_pixel = 0; end    1: begin at_line = 100; at_pixel = 77; end    2: begin at_line = 222; at_pixel = 0; end
	3: begin at_line = 223; at_pixel = 250; end    4: begin at_line = 221; at_pixel = 0; end    default: begin at_line = 223; at_pixel = 100; end endcase
always @(posedge clk) begin
	n <= n + 1;
	if (ce && v - 16 == at_line && h == at_pixel && STALL != 0) left <= STALL; else if (left != 0) left <= left - 1;
	busy <= left != 0 || n[1:0] == 0;
end

byte unsigned seen [0:FRAMES-1][0:57343]; reg [1:0] slot [0:FRAMES-1]; reg has [0:FRAMES-1];
reg hold = 0; reg [100:0] was;
always @(posedge clk) if (!reset) begin
	hold <= rwe && busy; was <= {ra, rb, rd};
	if (hold && (!rwe || was != {ra, rb, rd})) fail("a held write changed");
	if (meta || err) begin if (wrong < 100) fail(err ? "the owner's error flag" : "the wrapper's error flag"); wrong <= wrong + 100; end
	if (rwe && !busy) begin automatic reg [31:0] p = rb[0] ? rd[31:0] : rd[63:32]; automatic int x = p[7:0], y = p[15:8], k = int'(p[23:16]) - FIRST, w;
		w = ROT == 0 ? x * 224 + 223 - y : ROT == 1 ? (255 - x) * 224 + y : y * 256 + x;
		if (FIRST != 0 && k >= 0 && k < FRAMES) begin
			words <= words + 1;
			if (rb != 8'h0F && rb != 8'hF0 || {ra[19:0], rb[4]} != 21'(w) || ra[28:22] != 7'h12) fail("a pixel at the wrong place");
			if (has[k] && slot[k] != ra[21:20]) fail("a pixel in another buffer");
			has[k] <= 1; slot[k] <= ra[21:20]; seen[k][y * 256 + x] <= seen[k][y * 256 + x] + 1;
		end
	end
end
initial begin
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("stall=%d", STALL));
	for (int k = 0; k < FRAMES; k++) begin has[k] = 0; for (int i = 0; i < 57344; i++) seen[k][i] = 0; end
	repeat (100) @(posedge clk); reset = 0;
	while (!fben && f < 12) @(posedge clk);
	if (!fben) fail("no framebuffer");
	FIRST = f + 1;
	while (f < FIRST + FRAMES) begin @(posedge clk); if (!fben) begin fail("the framebuffer went away"); break; end end
	repeat (20000) @(posedge clk);
	for (int k = 0; k < FRAMES; k++) for (int i = 0; i < 57344; i++) begin if (seen[k][i] == 0) missing++; if (seen[k][i] > 1) twice++; end
	if (missing + twice != 0) fail("pixels not written once");
	$display("%s heavyunit_rotate: rotation %0d, a stall of %0d clocks: %0d words of %0d, %0d lost, %0d written again, flags %b%b", wrong == 0 ? "PASS" : "FAIL", ROT, STALL, words, 57344 * FRAMES, missing, twice, meta, err);
	$finish;
end
endmodule
