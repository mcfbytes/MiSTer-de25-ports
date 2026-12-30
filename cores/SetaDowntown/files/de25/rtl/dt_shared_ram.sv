// SPDX-License-Identifier: GPL-3.0-or-later
// downtown_shared_ram (rtl/downtown/downtown_sub.sv) without a true dual-port block: two copies with one write port each. A read
// gives the word as it was before this clock's writes, and a port's own write its new data, as the DE10's altsyncram does.
// Both ports writing on one clock: B's word waits one clock and is read from its register meanwhile. The two CPUs write once in many
// clocks, so the place is free again; a third write on the next clock would be lost and sets `lost` (tb/de25/setadowntown_ram.sh).
`default_nettype none
module dt_shared_ram
(
	input  wire logic        clk,
	input  wire logic [10:0] a_addr, b_addr,
	input  wire logic  [7:0] a_data, b_data,
	input  wire logic        a_we, b_we,
	output wire logic  [7:0] a_q, b_q
);
(* ramstyle = "M20K" *) logic [7:0] ma [0:2047];
(* ramstyle = "M20K" *) logic [7:0] mb [0:2047];
logic        p_v = 1'b0;
logic [10:0] p_a;
logic  [7:0] p_d;
(* noprune *) logic lost = 1'b0;

wire         a_w  = a_we && !(b_we && a_addr == b_addr);
wire         both = a_w && b_we;
wire         we   = a_w || b_we || p_v;
wire  [10:0] wa   = p_v ? p_a : a_w ? a_addr : b_addr;
wire   [7:0] wd   = p_v ? p_d : a_w ? a_data : b_data;

logic  [7:0] ra, rb, fa_d, fb_d;
logic        fa = 1'b0, fb = 1'b0;
always_ff @(posedge clk) begin
	if (we) begin ma[wa] <= wd; mb[wa] <= wd; end
	ra <= ma[a_addr];
	rb <= mb[b_addr];
	// a word that comes while the waiting one is written takes its place in the register
	p_v <= p_v ? (a_w || b_we) : both;
	if (p_v ? b_we : 1'b1) begin p_a <= b_addr; p_d <= b_data; end
	else if (a_w)          begin p_a <= a_addr; p_d <= a_data; end
	if (p_v && both) lost <= 1'b1;
	fa   <= a_w || (p_v && p_a == a_addr);
	fa_d <= a_w ? a_data : p_d;
	fb   <= b_we || (p_v && p_a == b_addr);
	fb_d <= b_we ? b_data : p_d;
end
assign a_q = fa ? fa_d : ra;
assign b_q = fb ? fb_d : rb;
endmodule
`default_nettype wire
