// SPDX-License-Identifier: GPL-3.0-or-later
// A strict model of one of the board's SDRAM chips for tb/de25/pm_sdram_tb.sv: every command's spacing is checked, data is
// out only from tAC to tOH, and the gaps between refreshes are measured. Data in and out are separate ports, so the
// bench can delay each. After the Atari 7800 port's model of the same day.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module pm_sdram_chip #(parameter real TCK = 25000.0)
(
	input  wire        sck,
	input  wire  [2:0] cmd,          // nRAS, nCAS, nWE
	input  wire [12:0] A,
	input  wire  [1:0] BA,
	input  wire [15:0] din,
	output reg  [15:0] q,
	output reg         q_oe
);
// ps; the slowest figures seen for this family of 1.8 V parts, not one data sheet's (de25/NOTES.md, "SDRAM")
localparam real TRCD = 18000, TRP = 18000, TRAS = 48000, TRC = 66000, TRFC = 80000, TRRD = 15000, TWR = 15000;
localparam real TMRD = 2*TCK, TIS = 2000, TIH = 1000, TAC = 8000, TOH = 2500, TPOWER = 200000000.0;

reg  [15:0] mem [0:1048575];         // 2 MB: bank 0, columns 0 to 127
reg  [12:0] row [0:3];
reg         open [0:3];
real        tact [0:3], tpre [0:3];
real        t, tref, tmode, tcmd, tsck, worst, tready;
integer     i, viol, refs, inits, reads, writes;
reg         ready;
reg  [15:0] d1;
reg         v1;

task bad(input [8*40:1] what);
	begin
		viol = viol + 1;
		if (viol < 9) $display("  chip: %0s at %0t", what, $time);
	end
endtask

initial begin
	viol = 0; refs = 0; inits = 0; reads = 0; writes = 0; ready = 0; v1 = 0; q_oe = 0; q = 0; d1 = 0;
	tref = -1e9; tmode = -1e9; tcmd = 0; tsck = 0; worst = 0; tready = 0;
	for (i = 0; i < 4; i = i + 1) begin open[i] = 0; tact[i] = -1e9; tpre[i] = -1e9; row[i] = 0; end
end

// setup and hold of the command and address pins about the clock
always @(cmd or A or BA) begin
	if (ready && $realtime - tsck < TIH) bad("hold of a command pin");
	tcmd = $realtime;
end

always @(posedge sck) begin
	t = $realtime; tsck = t;
	v1 <= 0;
	if (ready && t - tcmd < TIS) bad("setup of a command pin");
	if (ready && t - tref > worst) worst = t - tref;
	if (ready && ^cmd === 1'bx) bad("X on the command pins");
	if (cmd !== 3'b111 && t - tmode < TMRD) bad("tMRD");
	case (cmd)
		3'b011: begin
			if (!ready) bad("ACTIVE before start-up ended");
			if (open[BA]) bad("ACTIVE to an open bank");
			if (BA != 0) bad("a bank the 2 MB map does not use");
			if (t - tpre[BA] < TRP) bad("tRP");
			if (t - tact[BA] < TRC) bad("tRC");
			if (t - tref < TRFC) bad("tRFC");
			for (i = 0; i < 4; i = i + 1) if (t - tact[i] < TRRD) bad("tRRD");
			open[BA] = 1; row[BA] = A; tact[BA] = t;
		end
		3'b101, 3'b100: begin
			if (!open[BA]) bad("READ or WRITE to a closed bank");
			if (t - tact[BA] < TRCD) bad("tRCD");
			if (!A[10]) bad("no auto precharge");
			if (A[9:7] != 0) bad("a column the 2 MB map does not use");
			if (cmd[0]) begin
				reads = reads + 1;
				if (A[12:11] != 0) bad("a read with a byte masked");
				d1 <= mem[{A[6:0], row[BA]}]; v1 <= 1;
				tpre[BA] = t + TCK;
			end
			else begin
				writes = writes + 1;
				if (^din === 1'bx) bad("write data not driven");
				if (A[12] == A[11]) bad("a byte write that is not one byte");
				if (!A[11]) mem[{A[6:0], row[BA]}][7:0]  = din[7:0];
				if (!A[12]) mem[{A[6:0], row[BA]}][15:8] = din[15:8];
				tpre[BA] = t + TWR;
			end
			if (tpre[BA] < tact[BA] + TRAS) tpre[BA] = tact[BA] + TRAS;
			open[BA] = 0;
		end
		3'b001: begin
			refs = refs + 1;
			if (!ready) inits = inits + 1;
			for (i = 0; i < 4; i = i + 1) if (open[i] || t - tpre[i] < TRP) bad("REFRESH, a bank not precharged");
			if (t - tref < TRFC) bad("tRFC, refresh to refresh");
			tref = t;
		end
		3'b010: begin
			if (!A[10]) bad("PRECHARGE of one bank");
			if (t < TPOWER) bad("a command in the first 200 us");
			for (i = 0; i < 4; i = i + 1) begin open[i] = 0; tpre[i] = t; end
		end
		3'b000: begin
			if (A !== 13'h220 || BA !== 0) bad("mode register value");
			if (inits < 8) bad("mode register before 8 refreshes");
			if (t - tref < TRFC) bad("tRFC to the mode register");
			tmode = t; ready = 1; tready = t; refs = 0;
		end
		default: ;
	endcase
end

// CAS latency 2: the word of a READ at edge n is good from tAC after edge n+1 to tOH after edge n+2
always @(posedge sck) begin
	if (v1) begin
		q_oe <= #(TOH) 1'b1;
		q    <= #(TOH) 16'hxxxx;
		q    <= #(TAC) d1;
	end
	else begin
		q_oe <= #(TOH) 1'b0;
		q    <= #(TOH) 16'hxxxx;
	end
end
endmodule
