// SPDX-License-Identifier: GPL-3.0-or-later
// emu, whole, with a plain SDRAM at its pins (cpc_sdram_tb.sv has the strict one) and a download lane at the mailbox's pace.
// The program reports by OUT (EFxx): 5A passed, else the number of the test that failed (tb/de25/cpc_machine.py).
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = cpc_machine_tb.clk;
assign outclk_1 = cpc_machine_tb.clk_ph;
assign locked = cpc_machine_tb.lock & ~rst;
endmodule

module cpc_machine_tb;
localparam integer T = 15624, P = 11500;
reg clk = 0, clk_ph = 0, c50 = 0, lock = 0;
always #(T/2) clk = ~clk;
initial begin #(T/2 + P); forever begin clk_ph = ~clk_ph; #(T/2); end end   // no `<= #(P)`: Verilator drops an edge that comes within P
always #10000 c50 = ~c50;
initial #1003000 lock = 1;

reg [127:0] status = 0;
reg         dl = 0, dl_wr = 0;
reg  [26:0] dl_addr = 0;
reg   [7:0] dl_data = 0;
wire        dl_wait;
wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nCAS, nRAS, nWE, CKE, SCK;
emu dut(.CLK_50M(c50), .RESET(1'b0), .SDRAM_CLK(SCK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(DQML),
	.SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE));

// ---- the chip: CL2, single words
reg [15:0] mem [0:(1<<24)-1];   // {ba, row, column[8:0]}: only the tape uses column bit 9
reg [12:0] row [0:3];
reg [15:0] d1 = 0, d2 = 0;
reg        r1 = 0, r2 = 0;
integer    reads = 0;
wire [23:0] ma = {BA, row[BA], A[8:0]};
always @(posedge SCK) begin
	r1 <= 0; r2 <= #(5000) r1; d2 <= #(5000) d1;   // tOH and the way back
	if (!nCS) case ({nRAS, nCAS, nWE})
		3'b011: row[BA] <= A;
		3'b101: begin r1 <= 1; d1 <= mem[ma]; reads <= reads + 1; end
		3'b100: begin if (!DQML) mem[ma][7:0] <= DQ[7:0]; if (!DQMH) mem[ma][15:8] <= DQ[15:8]; end
		default: ;
	endcase
end
assign DQ = r2 ? d2 : 16'hzzzz;   // the edge after READ to the next one, each 5 ns late

// ---- the Z80's strobes against the slots, the interrupts and the report
integer   strobes = 0, late = 0, m1s = 0, frames = 0, wrong = 0;
reg       oe_d = 0, we_d = 0, m1_d = 0, vs_d = 0, io_d = 0, seen = 0;
reg [7:0] rep = 0;
wire      io = dut.io_wr && dut.cpu_addr[15:8] == 8'hef;
always @(posedge clk) begin
	oe_d <= dut.sdram.oe; we_d <= dut.sdram.we; m1_d <= dut.m1; vs_d <= dut.vs; io_d <= io;
	if (!dut.reset && !dl) begin
		if ((dut.sdram.oe && !oe_d) || (dut.sdram.we && !we_d)) begin
			strobes <= strobes + 1;
			if (dut.sdram.q != 0) begin late <= late + 1; if (late == 0) $display("BENCH a strobe of the Z80 rises in slot %0d", dut.sdram.q); end
		end
		if (dut.m1 && !m1_d) m1s <= m1s + 1;
		if (dut.vs && !vs_d) frames <= frames + 1;
		if (io && !io_d && !seen) begin rep <= dut.cpu_dout; seen <= 1; end
	end
end

reg [7:0] rom [0:32767];
string    f;
integer   fast = 0, n, k;
initial begin
	void'($value$plusargs("rom=%s", f)); void'($value$plusargs("fast=%d", fast));
	$readmemh(f, rom);
	status[6] = fast != 0;
	#2000000 @(posedge clk); dl <= 1;
	repeat (50) @(posedge clk);
	for (n = 0; n < 32768; n = n + 1) begin
		dl_addr <= 27'(n); dl_data <= rom[n]; dl_wr <= 1; @(posedge clk); dl_wr <= 0;
		for (k = 0; k < 6; k = dl_wait ? 0 : k + 1) @(posedge clk);
	end
	repeat (100) @(posedge clk); dl <= 0;
	for (k = 0; k < 4000000 && !seen; k = k + 1) @(posedge clk);
	if (k >= 4000000) $display("BENCH no report: %0d opcodes, last address %h", m1s, dut.cpu_addr);
	else if (rep != 8'h5a) $display("BENCH test %0d failed", rep);
	if (seen && rep == 8'h5a && late == 0 && strobes > 20000 && dut.sdram.vram_req !== 1'bx)
		$display("PASS cpc_machine, %s timing: %0d opcodes, %0d SDRAM requests all in slot 0, %0d reads, %0d clocks to the report",
			fast != 0 ? "fast" : "original", m1s, strobes, reads, k);
	else $display("FAIL cpc_machine: report %h, %0d opcodes, %0d of %0d requests outside slot 0", rep, m1s, late, strobes);
	$finish;
end
endmodule
