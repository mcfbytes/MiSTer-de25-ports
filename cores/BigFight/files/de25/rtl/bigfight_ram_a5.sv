// SPDX-License-Identifier: GPL-3.0-or-later
// Big Fight's RAM shapes on Agilex 5, in place of the DE10 text's altsyncram and altdpram (de25/NOTES.md, "RAMs").
// BIGFIGHT_RAM_X, for simulation: a read that the block RAM leaves undefined gives the word turned over.
`default_nettype none

// Two ports on one clock, each with a read enable that holds its output. A port that writes reads its new data.
// ROUND 1: a word the other port writes on that clock is read as the new one; ROUND 0: undefined, no user looks.
module bigfight_a5_tdp #(parameter integer AW = 8, DW = 8, ROUND = 0)
(
	input  wire          clk,
	input  wire [AW-1:0] aa,
	input  wire          awe,
	input  wire [DW-1:0] ad,
	input  wire          are,
	output wire [DW-1:0] aq,
	input  wire [AW-1:0] ba,
	input  wire          bwe,
	input  wire [DW-1:0] bd,
	input  wire          bre,
	output wire [DW-1:0] bq
);
(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:(1<<AW)-1];
reg [DW-1:0] ra, rb, ha, hb, fa, fb;
reg          ea = 1'b0, eb = 1'b0, xa = 1'b0, xb = 1'b0;
// Always 0: without it a port B that never writes is built as a second copy of the RAM.
(* preserve *) reg never = 1'b0;
always @(posedge clk) never <= 1'b0;
wire bw = bwe | never;

always @(posedge clk) begin
	if (awe) begin
		mem[aa] <= ad;
		ra <= ad;
	end
	else ra <= mem[aa];
end
always @(posedge clk) begin
	if (bw) begin
		mem[ba] <= bd;
		rb <= bd;
	end
	else rb <= mem[ba];
end
always @(posedge clk) begin
	ea <= are;
	eb <= bre;
	xa <= !awe && bw && aa == ba;
	xb <= !bw && awe && aa == ba;
	fa <= bd;
	fb <= ad;
	ha <= aq;
	hb <= bq;
end
generate if (ROUND != 0) begin : g_round
	assign aq = !ea ? ha : xa ? fa : ra;
	assign bq = !eb ? hb : xb ? fb : rb;
end
else begin : g_plain
`ifdef BIGFIGHT_RAM_X
	assign aq = !ea ? ha : xa ? ~fa : ra;
	assign bq = !eb ? hb : xb ? ~fb : rb;
`else
	assign aq = !ea ? ha : ra;
	assign bq = !eb ? hb : rb;
`endif
end endgenerate
endmodule

// One write port with byte enables, one registered read port with an enable; a read of the word being written gives the old one.
module bigfight_a5_sdp_be #(parameter integer WORDS = 80, AW = 7, BYTES = 4)
(
	input  wire               clk,
	input  wire               we,
	input  wire      [AW-1:0] wa,
	input  wire [8*BYTES-1:0] wd,
	input  wire   [BYTES-1:0] be,
	input  wire               re,
	input  wire      [AW-1:0] ra,
	output reg  [8*BYTES-1:0] q
);
(* ramstyle = "M20K" *) reg [BYTES-1:0][7:0] mem [0:WORDS-1];
integer i;
always @(posedge clk) begin
	if (we) for (i = 0; i < BYTES; i = i + 1) if (be[i]) mem[wa][i] <= wd[8*i +: 8];
	if (re) q <= mem[ra];
end
endmodule

// Written on the clock, read without one: rows of 32 words in MLABs. A word may be read from the clock after its write on.
module bigfight_a5_mlab #(parameter integer DW = 8, AW = 5)
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire [AW-1:0] ra,
	output wire [DW-1:0] q
);
genvar r;
generate if (AW <= 5) begin : g_one
	bigfight_a5_mlab_row #(.DW(DW), .AW(AW)) row(.clk(clk), .we(we), .wa(wa), .wd(wd), .ra(ra), .q(q));
end
else begin : g_rows
	wire [DW-1:0] rq [0:(1<<(AW-5))-1];
	for (r = 0; r < (1<<(AW-5)); r = r + 1) begin : g_row
		bigfight_a5_mlab_row #(.DW(DW), .AW(5)) row(.clk(clk), .we(we && wa[AW-1:5] == r), .wa(wa[4:0]), .wd(wd), .ra(ra[4:0]), .q(rq[r]));
	end
	assign q = rq[ra[AW-1:5]];
end endgenerate
endmodule

module bigfight_a5_mlab_row #(parameter integer DW = 8, AW = 5)
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire [AW-1:0] ra,
	output wire [DW-1:0] q
);
`ifdef ALTERA_RESERVED_QIS
// Quartus: named, since only CONSTRAINED_DONT_CARE times the path from a write to its read in the next clock.
altdpram #(
	.width(DW), .widthad(AW), .width_byteena(1), .indata_reg("INCLOCK"), .wraddress_reg("INCLOCK"), .wrcontrol_reg("INCLOCK"),
	.rdaddress_reg("UNREGISTERED"), .rdcontrol_reg("UNREGISTERED"), .outdata_reg("UNREGISTERED"),
	.indata_aclr("OFF"), .wraddress_aclr("OFF"), .wrcontrol_aclr("OFF"), .rdaddress_aclr("OFF"), .rdcontrol_aclr("OFF"), .outdata_aclr("OFF"),
	.ram_block_type("MLAB"), .read_during_write_mode_mixed_ports("CONSTRAINED_DONT_CARE"), .intended_device_family("Agilex 5"), .lpm_type("altdpram")
) mlab (.inclock(clk), .wren(we), .data(wd), .wraddress(wa), .byteena(1'b1), .rdaddress(ra), .q(q));
`else
reg [DW-1:0] mem [0:(1<<AW)-1];
always @(posedge clk) if (we) mem[wa] <= wd;
assign q = mem[ra];
`endif
endmodule

// One write and one read port for a queue: ra is the NEXT clock's address, q the word there, one just written included.
module bigfight_a5_ahead #(parameter integer AW = 8, DW = 8)
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire [AW-1:0] ra,
	output wire [DW-1:0] q
);
(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:(1<<AW)-1];
reg [DW-1:0] rq, fq;
reg          fwd = 1'b0;
always @(posedge clk) begin
	if (we) mem[wa] <= wd;
`ifdef BIGFIGHT_RAM_X
	rq <= (we && wa == ra) ? ~wd : mem[ra];
`else
	rq <= mem[ra];
`endif
	fq  <= wd;
	fwd <= we && wa == ra;
end
assign q = fwd ? fq : rq;
endmodule
`default_nettype wire
