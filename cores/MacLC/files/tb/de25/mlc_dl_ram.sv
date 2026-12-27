// SPDX-License-Identifier: GPL-3.0-or-later
// Stands in for verilator/sim_ram.v under upstream's verilator/tb_dl_cpu_seam.v: the same ports, but rtl/sdram.v as the
// DE25-Nano builds it and a plain chip behind them. The bench has one clock, clk_sys; clk_mem is made here, aligned.
`timescale 1ns/1ps

module sim_ram (
	input         clk, reset,
	input  [15:0] din,
	output [15:0] dout,
	input  [24:0] addr,
	input   [1:0] ds,
	input         oe, we,
	input         flp_win,
	input  [23:0] flp_addr,
	input         flp_guard,
	input         dl_req, dl_slot,
	input  [23:0] dl_addr,
	input  [15:0] dl_din,
	output        dl_ack,
	output        cpu_done,
	output [15:0] cpu_dout,
	input  [31:0] frame_count
);

// two clocks to one of the bench's 32 ns
reg c64 = 0;
always @(posedge clk) begin c64 = 1; #8 c64 = 0; #8 c64 = 1; #8 c64 = 0; end
reg [2:0] ph = 3'd1;                   // even after each edge that clk_sys has too
always @(posedge c64) ph <= ph + 3'd1;
wire s = ph[0];

// MacLC.sv's request registers on clk_sys
reg        oe_q = 0, we_q = 0, req_q = 0, slot_q = 0;
reg [24:0] addr_q = 0; reg [23:0] dla_q = 0; reg [15:0] din_q = 0, dld_q = 0; reg [1:0] ds_q = 0;
always @(posedge c64) if(s) begin
	oe_q <= oe; we_q <= we; addr_q <= addr; din_q <= din; ds_q <= ds;
	req_q <= dl_req; slot_q <= dl_slot; dla_q <= dl_addr; dld_q <= dl_din;
end

// the CPU takes its data two clk_sys after it saw done; this bench takes it with done, so done comes that much later
wire      done;
reg [2:0] done_d = 0;
always @(posedge c64) if(!done) done_d <= 0; else if(s) done_d <= {done_d[1:0], 1'b1};
assign cpu_done = done && done_d[2];

wire [12:0] A; wire [1:0] BA, DM; wire ncs, nras, ncas, nwe;
wire [15:0] wr; reg [15:0] rd = 0;
sdram u (.sd_clk(), .sd_data(wr), .sd_data_in(rd), .sd_addr(A), .sd_dqm(DM), .sd_ba(BA), .sd_cs(ncs), .sd_we(nwe),
	.sd_ras(nras), .sd_cas(ncas), .clk_sd(1'b0), .init(reset), .clk_64(c64), .clk_8(~ph[2]), .din(din_q), .dout(dout),
	.addr(addr_q[23:0]), .ds(ds_q), .oe(oe_q), .we(we_q), .flp_win(flp_win), .flp_addr(flp_addr), .flp_guard(flp_guard),
	.dl_req(req_q), .dl_slot(slot_q), .dl_addr(dla_q), .dl_din(dld_q), .dl_ack(dl_ack), .eth_req(1'b0), .eth_we(1'b0),
	.eth_addr(24'd0), .eth_din(16'd0), .eth_ack(), .eth_dout(), .cpu_done(done), .cpu_dout(cpu_dout));

// the chip: no timing rules (mlc_sdram.sh has those). A word is on the pins for the clock edge the controller takes it on
reg [15:0] mem [0:(1<<23)-1];          // by the controller's word address
reg [11:0] row [0:3];
reg [22:0] ra; reg rq = 0;
wire [22:0] ca = {A[8], BA, row[BA], A[7:0]};
always @(posedge c64) begin
	rq <= 0;
	case({ncs, nras, ncas, nwe})
		4'b0011: row[BA] <= A[11:0];
		4'b0101: begin ra <= ca; rq <= 1; end
		4'b0100: begin
			if(!DM[1]) mem[ca][15:8] <= wr[15:8];
			if(!DM[0]) mem[ca][7:0]  <= wr[7:0];
		end
		default: ;
	endcase
	rd <= rq ? mem[ra] : 16'hXXXX;
end

endmodule
