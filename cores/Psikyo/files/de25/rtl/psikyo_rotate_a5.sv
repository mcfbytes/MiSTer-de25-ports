// SPDX-License-Identifier: GPL-2.0-or-later
// sys/arcade_video.v's screen_rotate for the DE25-Nano, with half the writes: two dots of one 64-bit word go to the DDR
// together. HQ2x sends a dot every 35 ns here: one write a dot leaves no room on the fast DDR port (de25/NOTES.md, "DDR").
`default_nettype none
module psikyo_rotate_a5
(
	input  wire        CLK_VIDEO,
	input  wire        CE_PIXEL,

	input  wire  [7:0] VGA_R,
	input  wire  [7:0] VGA_G,
	input  wire  [7:0] VGA_B,
	input  wire        VGA_HS,
	input  wire        VGA_VS,
	input  wire        VGA_DE,

	input  wire        rotate_ccw,
	input  wire        no_rotate,
	input  wire        flip,
	input  wire        two_screen,   // not used by this core: 0
	output wire        video_rotated,

	output wire        FB_EN,
	output wire  [4:0] FB_FORMAT,
	output reg  [11:0] FB_WIDTH,
	output reg  [11:0] FB_HEIGHT,
	output wire [31:0] FB_BASE,
	output wire [13:0] FB_STRIDE,
	input  wire        FB_VBL,
	input  wire        FB_LL,

	output wire        DDRAM_CLK,
	input  wire        DDRAM_BUSY,
	output wire  [7:0] DDRAM_BURSTCNT,
	output wire [28:0] DDRAM_ADDR,
	output wire [63:0] DDRAM_DIN,
	output wire  [7:0] DDRAM_BE,
	output wire        DDRAM_WE,
	output wire        DDRAM_RD
);

localparam [6:0] MEM_BASE = 7'b0010010; // buffer at 0x24000000, 3x8MB

// ---- the framework's text: sizes, buffers, addresses
reg   [2:0] fb_en = 0;
reg  [11:0] hsz = 320, vsz = 240;
reg  [11:0] bwidth = 0;
reg  [22:0] bufsize = 0;
reg  [11:0] hcnt = 0, vcnt = 0;
wire [13:0] stride = {bwidth[11:2], 4'd0};
reg   [1:0] i_fb = 0, o_fb = 0;
reg         do_flip = 0;

assign FB_EN          = fb_en[2];
assign FB_FORMAT      = 5'b00110;
assign FB_BASE        = {MEM_BASE, o_fb, 23'd0};
assign FB_STRIDE      = stride;
assign video_rotated  = ~no_rotate;

function [1:0] buf_next(input [1:0] a, input [1:0] b);
	begin
		buf_next = 1;
		if ((a==0 && b==1) || (a==1 && b==0)) buf_next = 2;
		if ((a==1 && b==2) || (a==2 && b==1)) buf_next = 0;
	end
endfunction

always @(posedge CLK_VIDEO) begin
	do_flip   <= no_rotate && flip;
	FB_WIDTH  <= do_flip ? hsz : vsz;
	FB_HEIGHT <= do_flip ? vsz : hsz;
end

reg old_vbl = 0, old_vsb = 0, ready = 0;
always @(posedge CLK_VIDEO) begin
	old_vbl <= FB_VBL;
	old_vsb <= VGA_VS;

	if(FB_LL) begin
		if(~old_vbl & FB_VBL)  o_fb <= {1'b0,~i_fb[0]};
		if(~old_vsb & VGA_VS)  i_fb <= {1'b0,~i_fb[0]};
	end
	else begin
		if(~old_vsb & VGA_VS) begin
			i_fb  <= buf_next(i_fb,o_fb);
			ready <= 1;
		end
		if(~old_vbl & FB_VBL) begin
			if(~old_vsb & VGA_VS) o_fb <= i_fb;
			else if(ready)        o_fb <= buf_next(o_fb,i_fb);
			ready <= 0;
		end
	end
end

reg old_vs = 0, old_de = 0;
always @(posedge CLK_VIDEO) if(CE_PIXEL) begin
	old_vs <= VGA_VS;
	old_de <= VGA_DE;

	hcnt <= hcnt + 1'd1;
	if(~old_de & VGA_DE) begin
		hcnt <= 1;
		vcnt <= vcnt + 1'd1;
	end
	if(old_de & ~VGA_DE) begin
		hsz <= hcnt;
		if( do_flip ) bwidth <= hcnt + 2'd3;
	end
	if(~old_vs & VGA_VS) begin
		vsz <= vcnt;
		if( !do_flip ) bwidth <= vcnt + 2'd3;
		vcnt <= 0;
		fb_en <= {fb_en[1:0], ~no_rotate | flip};
	end
	if(old_vs & ~VGA_VS) bufsize <= (do_flip ? vsz : hsz ) * stride;
end

reg  [22:0] ram_addr = 0, next_addr = 0;
reg  [23:0] ram_data = 0;
reg         ram_wr = 0;
reg  [13:0] col = 0;                             // the next line's column, in bytes
// this dot: its place in the line, whether its line is the frame's last column, the line's end
reg  [10:0] x = 0, ram_x = 0;
reg         last = 0, line_end = 0;
reg         have = 0;                            // the line before this one is in the line buffer
always @(posedge CLK_VIDEO) begin
	ram_wr   <= 0;
	line_end <= 0;
	if(CE_PIXEL && FB_EN) begin
		if(~old_vs & VGA_VS) begin
			next_addr <=
				do_flip    ? bufsize-3'd4 :
				rotate_ccw ? (bufsize - stride) : {vsz-1'd1, 2'b00};
			col  <= rotate_ccw ? 14'd4 : {vsz-2'd2, 2'b00};
			last <= rotate_ccw & (vsz == 1);
			have <= 0;
		end
		if(VGA_DE) begin
			ram_wr <= 1;
			ram_data <= {VGA_B,VGA_G,VGA_R};
			ram_addr <= next_addr;
			ram_x <= old_de ? x : 11'd0;
			x <= old_de ? x + 1'd1 : 11'd1;
			next_addr <=
				do_flip    ? next_addr-3'd4 :
				rotate_ccw ? (next_addr - stride) : (next_addr + stride);
		end
		if(old_de & ~VGA_DE) begin
			line_end <= 1;
			have <= ~do_flip & (ram_addr[2] ^ rotate_ccw);
			if(~do_flip) begin
				next_addr <= rotate_ccw ? (bufsize - stride + col) : col;
				last <= rotate_ccw & (col[13:2] == vsz - 1'd1);
				col  <= rotate_ccw ? (col + 3'd4) : (col - 3'd4);
			end
		end
	end
end

// ---- the other half of the word. Turned: a line's neighbour is the next line, so the first of two waits in a line buffer.
// Upside down: it is the next dot, which waits in a register. A dot without a neighbour goes alone.
(* ramstyle = "M20K, no_rw_check" *) reg [23:0] line [0:2047];
reg  [23:0] line_q = 0;
reg  [23:0] w_data = 0, held = 0;
reg  [22:2] w_addr = 0;
reg   [1:0] w_fb = 0;
reg         w_wr = 0, w_flip = 0, w_first = 0, w_pair = 0, held_v = 0, w_end = 0;
always @(posedge CLK_VIDEO) begin
	if(ram_wr & (ram_addr[2] ^ rotate_ccw)) line[ram_x] <= ram_data;   // never while its answer is used
	line_q  <= line[ram_x];
end
always @(posedge CLK_VIDEO) begin
	w_wr    <= ram_wr;
	w_end   <= line_end;
	w_data  <= ram_data;
	w_addr  <= ram_addr[22:2];
	w_fb    <= i_fb;
	w_flip  <= do_flip;
	w_first <= (ram_addr[2] ^ rotate_ccw) & ~last;
	w_pair  <= have;
end

reg         p_wr = 0;
reg  [71:0] p = 0;                               // {buffer, word address, halves, high dot, low dot}
wire        keep = w_flip ? w_addr[2] : w_first; // the first of two: it waits
wire        two  = w_flip ? held_v : w_pair;
wire [23:0] mate = w_flip ? held : line_q;
reg  [22:3] held_a = 0;
reg   [1:0] held_f = 0;
always @(posedge CLK_VIDEO) begin
	p_wr <= 0;
	if(w_wr) begin
		held   <= w_data;
		held_a <= w_addr[22:3];
		held_f <= w_fb;
		held_v <= w_flip & w_addr[2];
		p_wr   <= ~keep;
		p      <= {w_fb, w_addr[22:3], w_addr[2] | two, ~w_addr[2] | two, w_addr[2] ? {w_data, mate} : {mate, w_data}};
	end
	else if(w_end & held_v) begin                // a line that ends in the middle of a word
		held_v <= 0;
		p_wr   <= 1;
		p      <= {held_f, held_a, 2'b10, held, held};
	end
end

// ---- the port may stay busy for longer than a word lasts: words wait. One that finds the queue full is lost and sets wq_lost
localparam WQB = 10;
(* ramstyle = "M20K, no_rw_check" *) reg [71:0] wq [0:2**WQB-1];
reg  [WQB:0] wq_wp = 0, wq_rp = 0;
reg   [71:0] wq_q = 0;
reg          wq_v = 0;
(* noprune *) reg wq_lost = 0;
wire         wq_full = wq_wp == {~wq_rp[WQB], wq_rp[WQB-1:0]};
wire         wq_get  = (wq_wp != wq_rp) & (~wq_v | ~DDRAM_BUSY);
always @(posedge CLK_VIDEO) begin
	if(p_wr & ~wq_full) wq[wq_wp[WQB-1:0]] <= p;
	if(wq_get) wq_q <= wq[wq_rp[WQB-1:0]];
end
always @(posedge CLK_VIDEO) begin
	if(p_wr & ~wq_full) wq_wp <= wq_wp + 1'd1;
	if(p_wr &  wq_full) wq_lost <= 1;
	if(wq_get) wq_rp <= wq_rp + 1'd1;
	if(~wq_v | ~DDRAM_BUSY) wq_v <= wq_get;
end

assign DDRAM_CLK      = CLK_VIDEO;
assign DDRAM_BURSTCNT = 8'd1;
assign DDRAM_ADDR     = {MEM_BASE, wq_q[71:50]};
assign DDRAM_BE       = {{4{wq_q[49]}}, {4{wq_q[48]}}};
assign DDRAM_DIN      = {8'd0, wq_q[47:24], 8'd0, wq_q[23:0]};
assign DDRAM_WE       = wq_v;
assign DDRAM_RD       = 1'b0;

endmodule
`default_nettype wire
