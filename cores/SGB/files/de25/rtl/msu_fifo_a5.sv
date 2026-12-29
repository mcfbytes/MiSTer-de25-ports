// SPDX-License-Identifier: GPL-3.0-or-later
// msu_fifo_a5.sv -- rtl/chip/MSU1/msu_fifo.v without dcfifo, a Cyclone V megafunction Quartus Prime Pro refuses: the
// SNES port's file, proven there against the megafunction's netlist. Both sides are on clk_sys here as there.

`default_nettype none

module sgb_fifo_a5 #(parameter WIDTH = 8, WIDTHU = 5) (
	input  wire              clock,
	input  wire              aclr,
	input  wire              sclr,
	input  wire [WIDTH-1:0]  data,
	input  wire              wrreq,
	input  wire              rdreq,
	output wire [WIDTH-1:0]  q,
	output wire              empty,
	output wire              full,
	output wire [WIDTHU-1:0] usedw
);

localparam [WIDTHU-1:0] LAST = {WIDTHU{1'b1}};

reg               empty_dff = 1'b0, full_dff = 1'b0, rd_ptr_lsb = 1'b0;
reg               is_0_n = 1'b0, is_1 = 1'b0, is_2 = 1'b0;
reg  [WIDTHU-1:0] low_addressa = '0, wr_ptr = '0, used = '0;
reg  [WIDTHU-2:0] rd_ptr_msb = '0;

wire              vr = rdreq & empty_dff;
wire              vw = wrreq & ~full_dff;
wire              is_0 = ~is_0_n;
wire              same = ~(vw ^ vr);
wire              will_0 = sclr | (is_1 & vr & ~vw) | (is_0 & same);
wire              will_1 = ~sclr & ((is_1 & same) | (is_0 & vw & ~vr) | (is_2 & vr & ~vw));
wire              will_2 = ~sclr & ((is_2 & same) | (is_1 & vw & ~vr) | ((used == 3) & vr & ~vw));
wire              wait_state = will_1 & vw;
wire [WIDTHU-1:0] rd_ptr = {rd_ptr_msb, ~rd_ptr_lsb};
wire [WIDTHU-1:0] rd_addr = vr ? rd_ptr : low_addressa;

always @(posedge clock or posedge aclr) begin
	if (aclr) begin
		empty_dff    <= 1'b0;
		full_dff     <= 1'b0;
		rd_ptr_lsb   <= 1'b0;
		is_0_n       <= 1'b0;
		is_1         <= 1'b0;
		is_2         <= 1'b0;
		low_addressa <= '0;
		wr_ptr       <= '0;
		used         <= '0;
		rd_ptr_msb   <= '0;
	end
	else begin
		empty_dff    <= ~(will_0 | wait_state) & ~sclr;
		full_dff     <= ~sclr & ((vw & ~vr & (used == LAST)) | (full_dff & same));
		low_addressa <= sclr ? '0 : rd_addr;
		if (vr | sclr) rd_ptr_lsb <= ~rd_ptr_lsb & ~sclr;
		is_0_n       <= ~will_0;
		is_1         <= will_1;
		is_2         <= will_2;
		if (sclr) rd_ptr_msb <= '0; else if (vr & ~rd_ptr_lsb) rd_ptr_msb <= rd_ptr_msb + 1'd1;
		if (sclr) wr_ptr <= '0; else if (vw) wr_ptr <= wr_ptr + 1'd1;
		if (sclr) used <= '0; else if (vw ^ vr) used <= vw ? used + 1'd1 : used - 1'd1;
	end
end

// The netlist's RAM: write port at wr_ptr, read address registered, q unregistered (one clock from rd_addr).
reg [WIDTH-1:0] ram [0:(1<<WIDTHU)-1];
reg [WIDTH-1:0] q_r = '0;
integer         m;
initial for (m = 0; m < (1<<WIDTHU); m = m + 1) ram[m] = '0;
always @(posedge clock) begin
	if (vw) ram[wr_ptr] <= data;
	q_r <= ram[rd_addr];
end

assign q     = q_r;
assign empty = ~empty_dff;
assign full  = full_dff;
assign usedw = used;

endmodule

// ---------------------------------------------------------------------------------------------------------------
module msu_fifo #(parameter WIDTH = 32, DEPTH = 10) (
	input  wire             aclr,

	input  wire             wrclk,
	input  wire             wrreq,
	input  wire [WIDTH-1:0] data,
	output wire             wrfull,
	output wire [DEPTH-1:0] wrusedw,

	input  wire             rdclk,
	input  wire             rdreq,
	output wire [WIDTH-1:0] q,
	output wire             rdempty,
	output wire [DEPTH-1:0] rdusedw
);

sgb_fifo_a5 #(.WIDTH(WIDTH), .WIDTHU(DEPTH)) fifo (
	.clock (wrclk),
	.aclr  (aclr),
	.sclr  (1'b0),
	.data  (data),
	.wrreq (wrreq),
	.rdreq (rdreq),
	.q     (q),
	.empty (rdempty),
	.full  (wrfull),
	.usedw (wrusedw)
);

assign rdusedw = wrusedw;

endmodule

`default_nettype wire
