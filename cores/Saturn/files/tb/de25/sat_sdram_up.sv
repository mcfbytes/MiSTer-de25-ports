// SPDX-License-Identifier: GPL-3.0-or-later
// Upstream's own controller (rtl/sdram1.sv, renamed up_sdram1 by sat_sdram.sh) behind sdram1_a5's ports, with a chip that
// checks no timing: it shows that sat_sdram_tb launches and takes its data as the DE10 build does.
`timescale 1ps/1ps
module sdram1 #(parameter integer TV = 15, TS = 13)
(
	inout  wire [15:0] SDRAM_DQ, output wire [12:0] SDRAM_A, output wire SDRAM_DQML, SDRAM_DQMH, output wire [1:0] SDRAM_BA,
	output wire SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CLK, SDRAM_CKE,
	input  wire init, clk, clk_sdr, clk_sys, sync, quiesce, output wire parked, output wire [2:0] dot_phase,
	input  wire [17:1] addr_a0, input wire [16:1] addr_a1, input wire [63:0] din_a, input wire [7:0] wr_a, input wire rd_a, output wire [31:0] dout_a0, dout_a1,
	input  wire [17:1] addr_b0, input wire [16:1] addr_b1, input wire [63:0] din_b, input wire [7:0] wr_b, input wire rd_b, output wire [31:0] dout_b0, dout_b1,
	input  wire [19:1] ch2addr, input wire [15:0] ch2din, input wire [1:0] ch2wr, input wire ch2rd, output wire [15:0] ch2dout, output wire ch2rdy
);
wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire ncs, nwe, nras, ncas; wire ready = u.init_done; reg dq_oe = 0;
assign parked = 1'b1, dot_phase = 3'd0, SDRAM_nCS = 1'b0, SDRAM_nWE = 1'b1, SDRAM_nRAS = 1'b1, SDRAM_nCAS = 1'b1, SDRAM_CLK = 1'b0, SDRAM_A = 0, SDRAM_BA = 0;
assign {SDRAM_DQMH, SDRAM_DQML} = 0, SDRAM_CKE = 1'b1;
up_sdram1 u(.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .init(init), .clk(clk), .sync(sync),
	.addr_a0(addr_a0), .addr_a1(addr_a1), .din_a(din_a), .wr_a(wr_a), .rd_a(rd_a), .dout_a0(dout_a0), .dout_a1(dout_a1),
	.addr_b0(addr_b0), .addr_b1(addr_b1), .din_b(din_b), .wr_b(wr_b), .rd_b(rd_b), .dout_b0(dout_b0), .dout_b1(dout_b1),
	.ch2addr(ch2addr), .ch2din(ch2din), .ch2wr(ch2wr), .ch2rd(ch2rd), .ch2dout(ch2dout), .ch2rdy(ch2rdy));
// {bank[1:0], row[9:0], col[7:0]}: 0 to 1 VRAM A and B, 2 the sound RAM
reg [15:0] m [0:(1<<20)-1]; reg [9:0] row [0:3]; reg [15:0] p1 = 16'hzzzz, p2 = 16'hzzzz, p3 = 16'hzzzz; integer i;
assign dq = p3;
always @(posedge clk_sdr) begin
	p3 <= #6000 p2; p2 <= p1; p1 <= 16'hzzzz;
	if (!ncs && ready) case ({nras, ncas, nwe})
		3'b011: row[ba] <= a[9:0];
		3'b101: p1 <= m[{ba, row[ba], a[7:0]}];
		3'b100: begin if (!a[11]) m[{ba, row[ba], a[7:0]}][7:0] <= dq[7:0]; if (!a[12]) m[{ba, row[ba], a[7:0]}][15:8] <= dq[15:8]; end
		default: ;
	endcase
end
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout, output oe_out);
assign dataout = outclock ? datain_h : datain_l;
endmodule
