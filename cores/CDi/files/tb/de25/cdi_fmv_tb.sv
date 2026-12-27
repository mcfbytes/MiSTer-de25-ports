// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_fmv.sh: the whole video decoder (rtl/vmpeg/fmv/mpeg_video.sv, its four CPUs with their firmware, the player)
// on an MPEG-1 elementary stream. One line a decoded picture: the clock it was ready at and a sum of its pixels in the
// picture memory. FMV_DE10: the DE10 text on upstream's DDR model at 15 clocks a read. Without it: the DE25 text on
// sys/de25/ddr_ll.sv and an AXI memory that answers in order after RL and WL ns.
`timescale 1ns/1ps
`include "vmpeg_util.svh"
`include "videotypes.svh"
`include "bus.svh"

module cdi_fmv_tb;
parameter PICTURES = 20;
parameter RL = 250;                 // ns, AR taken to the first beat
parameter WL = 150;                 // ns, a burst's last word to its answer
localparam BYTES = 1 << 22;

bit clk = 0, clk30 = 0;
always #5.814 clk = ~clk;
always #16.667 clk30 = ~clk30;

/////////////////////////////// the stream, as fast as the FIFO takes it

bit [7:0] stream [0:BYTES-1];
int       len = 0, pos = 0, fd;
string    name;
initial begin
	if (!$value$plusargs("stream=%s", name)) $fatal(1, "FAIL cdi_fmv: no +stream");
	fd = $fopen(name, "rb");
	if (fd == 0) $fatal(1, "FAIL cdi_fmv: cannot read the stream");
	len = $fread(stream, fd);
end

bit        reset = 1, enable = 0, strobe = 0, full;
bit  [7:0] data = 0;
bit  [2:0] pace = 0;
always @(posedge clk30) begin
	pace <= pace + 1;
	strobe <= enable && pace == 0 && !full && pos < len;
	if (enable && pace == 0 && !full && pos < len) begin
		data <= stream[pos];
		pos  <= pos + 1;
	end
end

/////////////////////////////// a short field of real lines: 8 blank and 88 shown, one picture a field at most

int  hc = 0, vc = 0;
always @(posedge clk30) begin
	hc <= hc == 1919 ? 0 : hc + 1;
	if (hc == 1919) vc <= vc == 95 ? 0 : vc + 1;
end
wire hs = hc < 140, hb = hc < 360, vs = vc < 3, vb = vc < 8;

ddr_if ddr ();
rgb888_s vid;

mpeg_video video (
	.clk30(clk30), .clk_mpeg(clk), .reset(reset), .dsp_enable(enable), .clear_fifo(1'b0), .reset_persistent_storage(reset),
	.playback_active(1'b0), .synchronous_playback(1'b0), .decoder_active(1'b1), .single_step(enable), .slow_motion(3'd0),
	.data_byte(data), .data_strobe(strobe), .fifo_full(full), .ddrif(ddr), .vidout(vid),
	.vcd_pixel_clock(1'b0), .debug_activate_vcd_filter(1'b0), .hsync(hs), .vsync(vs), .hblank(hb), .vblank(vb),
	.display_offset_y(9'd0), .display_offset_x(9'd0), .window_offset_y(9'd0), .window_offset_x(9'd0),
	.window_width(9'd352), .window_height(9'd288), .show_on_next_video_frame(1'b1),
	.event_sequence_end(), .event_frame_decoded(), .event_buffer_underflow(), .event_picture_starts_display(),
	.picture_selected(), .event_picture_status(), .event_end_of_display(), .event_last_picture_starts_display(),
	.event_first_intra_frame_gop_starts_display(), .event_first_intra_frame_seq_starts_display(), .pictures_in_fifo(),
	.demuxer_decoding_timestamp(33'sd0), .demuxer_decoding_timestamp_updated(1'b0), .demuxer_system_clock_reference(33'sd0),
	.dclk(32'sd0), .decoder_width(), .decoder_height(), .decoder_timecode(), .decoder_frameperiod_90khz(),
	.decoder_frameperiod_rawhdr(), .display_width(), .display_height(), .display_video_status(), .display_timecode(),
	.display_frameperiod_rawhdr()
);

/////////////////////////////// the picture memory, 16 MB

bit [63:0] mem [0:2**21-1];
longint    now = 0;
always @(posedge clk) now <= now + 1;

`ifdef FMV_DE10
int        lat = 0;
bit  [7:0] left = 0;
bit [28:0] ra;
bit        bsy = 0, rdy = 0;
bit [63:0] q;
assign ddr.busy = bsy;
assign ddr.rdata = q;
assign ddr.rdata_ready = rdy;
always @(posedge clk) begin
	rdy <= 0;
	if (ddr.write && !bsy) mem[ddr.addr[20:0]] <= ddr.wdata;
	if (ddr.read && !bsy) begin lat <= 13; left <= ddr.burstcnt; ra <= ddr.addr; bsy <= 1; end
	if (bsy) begin
		if (lat > 0) lat <= lat - 1;
		else begin
			q <= mem[ra[20:0]]; ra <= ra + 1; rdy <= 1; left <= left - 1;
			if (left == 1) bsy <= 0;
		end
	end
end
`else
bit          ak = 0, rst = 1;
always #5 ak = ~ak;                 // the port's clock without MISTER_DE25_DDRAM2_FAST
wire         awv, wl, wv, arv;
wire  [39:0] awa, ara;
wire   [7:0] awl, arl;
wire [255:0] wd;
wire  [31:0] ws;
bit          bv = 0, rv = 0, rl = 0;
bit  [255:0] rd;
ddr_ll #(.DDR_LO(32'h0), .DDR_HI(32'h4000_0000), .DDR_OFS(32'h0), .MAXB(16)) port (
	.c_clk(clk), .c_rst(rst), .c_req(1'b0), .c_address(ddr.addr), .c_burstcount(ddr.burstcnt), .c_waitrequest(ddr.busy),
	.c_readdata(ddr.rdata), .c_readdatavalid(ddr.rdata_ready), .c_read(ddr.read), .c_writedata(ddr.wdata),
	.c_byteenable(ddr.byteenable), .c_write(ddr.write), .clk(ak), .rst(rst), .run(!rst), .idle(), .drained(), .oob_ev(),
	.rerr(), .port_open(), .m_awid(), .m_awaddr(awa), .m_awlen(awl), .m_awuser(), .m_awvalid(awv), .m_awready(1'b1),
	.m_wdata(wd), .m_wstrb(ws), .m_wlast(wl), .m_wvalid(wv), .m_wready(1'b1), .m_bid(5'd0), .m_bresp(2'd0), .m_bvalid(bv),
	.m_bready(), .m_arid(), .m_araddr(ara), .m_arlen(arl), .m_aruser(), .m_arvalid(arv), .m_arready(1'b1), .m_rid(5'd0),
	.m_rdata(rd), .m_rresp(2'd0), .m_rlast(rl), .m_rvalid(rv), .m_rready()
);
initial begin #200 rst = 0; end
bit [39:0] awq [$], arq [$];
bit  [7:0] arn [$];
realtime   art [$], bt [$];
bit [18:0] wa, xa;
int        wb = 0, rb = 0;
always @(posedge ak) begin
	if (awv) awq.push_back(awa);
	if (wv) begin
		if (awq.size() == 0) begin $display("FAIL cdi_fmv: a write word before its address"); $finish; end
		wa = awq[0][23:5] + 19'(wb);
		for (int i = 0; i < 32; i++) if (ws[i]) mem[{wa, 2'(i / 8)}][8 * (i % 8) +: 8] = wd[8 * i +: 8];
		wb = wb + 1;
		if (wl) begin wb = 0; void'(awq.pop_front()); bt.push_back($realtime + WL); end
	end
	bv <= 0;
	if (bt.size() != 0 && bt[0] <= $realtime) begin bv <= 1; void'(bt.pop_front()); end
	if (arv) begin arq.push_back(ara); arn.push_back(arl); art.push_back($realtime + RL); end
	rv <= 0;
	if (art.size() != 0 && art[0] <= $realtime) begin
		xa = arq[0][23:5] + 19'(rb);
		rv <= 1; rd <= {mem[{xa, 2'd3}], mem[{xa, 2'd2}], mem[{xa, 2'd1}], mem[{xa, 2'd0}]}; rl <= rb == int'(arn[0]);
		rb = rb + 1;
		if (rb > int'(arn[0])) begin rb = 0; void'(arq.pop_front()); void'(arn.pop_front()); void'(art.pop_front()); end
	end
end
`endif

/////////////////////////////// each picture, 2000 clocks after the decoder gave it to the player

function automatic bit [31:0] plane(input bit [28:0] a, input int w, input int h, input int stride, input bit [31:0] s);
	bit [63:0] x;
	bit [31:0] c;
	c = s;
	for (int y = 0; y < h; y++) for (int i = 0; i < w; i++) begin
		x = mem[21'((int'(a[23:0]) + y * stride + i) / 8)];
		c = (c ^ 32'(x[8 * ((int'(a[2:0]) + y * stride + i) % 8) +: 8])) * 32'd16777619;
	end
	return c;
endfunction

int          n = 0;
planar_yuv_s p, pq [$];
longint      tq [$];
longint      t_last = 0, t_pic, worst = 0;
bit   [31:0] sum;
always @(posedge clk) begin
	if (video.just_decoded_commit) begin
		pq.push_back(video.just_decoded); tq.push_back(now);
	end
	if (tq.size() != 0 && now >= tq[0] + 2000) begin
		p = pq.pop_front(); t_pic = tq.pop_front();
		sum = plane(p.y_adr, int'(p.width), int'(p.height), int'(p.luma_width), 32'h811c9dc5);
		sum = plane(p.u_adr, int'(p.width) / 2, int'(p.height) / 2, int'(p.chroma_width), sum);
		sum = plane(p.v_adr, int'(p.width) / 2, int'(p.height) / 2, int'(p.chroma_width), sum);
		$display("PIC %0d status %0d size %0dx%0d sum %08x clocks %0d", n, p.video_status, p.width, p.height, sum, t_pic - t_last);
		if (n > 0 && t_pic - t_last > worst) worst = t_pic - t_last;
		t_last = t_pic;
		n <= n + 1;
	end
end

/////////////////////////////// the player: from a line's start to the last word of its rows

longint l_t = 0, l_max = 0;
bit     l_open = 0;
int     lines = 0, late = 0;
always @(posedge clk) begin
	if (video.frameplayer.vblank_clkddr) l_open <= 0;
	else if (video.frameplayer.new_line_started_clkddr && video.frameplayer.fetch_and_show_frame) begin
		if (l_open) late <= late + 1;
		l_open <= 1; l_t <= now; lines <= lines + 1;
	end else if (l_open && now > l_t + 4 && video.frameplayer.fetchstate == 0 && video.frameplayer.y_requested &&
		video.frameplayer.u_requested && video.frameplayer.v_requested) begin
		l_open <= 0;
		if (now - l_t > l_max) l_max <= now - l_t;
	end
end

initial begin
	repeat (40) @(negedge clk30); reset = 0;
	repeat (40) @(negedge clk30); enable = 1;
	while (n < PICTURES && now < 64'd6000000 * PICTURES) @(negedge clk30);
	$display("LINES %0d, longest fetch %0d clocks of 5504, %0d not finished at the next line", lines, l_max, late);
	$display("TIME %0d clocks for %0d pictures, slowest %0d", t_last, n, worst);
	$display("%s cdi_fmv arm: %0d pictures", n == PICTURES && late == 0 && lines > 1000 ? "DONE" : "FAIL", n);
	$finish;
end
endmodule
