// SPDX-License-Identifier: GPL-3.0-or-later
// A strict model of the board's SDRAM for the core's benches (tb/de25/a78_sdram_tb.sv, a78_clksw_tb.sv).
`timescale 1ps/1ps
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule

// one x16 chip: every command's spacing checked, data out only between tAC and tOH, contents lost without refresh
module chip #(parameter real TCK=17460.0, parameter FULL=0)   // FULL: every cell, else 64K of them, folded
(input sck, input [2:0] cmd, input [12:0] A, input [1:0] BA, inout [15:0] DQ, output reg [31:0] viol, output reg [31:0] refs);
	// ps; the slowest grade of the figures seen for this family of 1.8 V parts, not one sheet's (de25/NOTES.md)
	localparam real TRCD=18000, TRP=18000, TRAS=48000, TRC=66000, TRFC=80000, TRRD=15000, TWR=15000, TAC=8000, TOH=2500;
	localparam real TREFI_MAX=62500000.0;   // a gap of 62.5 us is 8 missed refreshes, the most a sheet allows
	reg [15:0] mem [0:(FULL ? 16777215 : 65535)];
	reg [12:0] row [0:3]; reg open [0:3]; real tact [0:3], tpre [0:3], tref, tany, t;
	reg [15:0] o; reg oe; reg [15:0] d1, d2; reg v1; integer i; reg ready, chkref; integer inits; real worst;
	assign DQ = oe ? o : 16'hzzzz;
	function [23:0] ix(input [1:0] b, input [12:0] r, input [8:0] c); ix = FULL ? {b, r, c} : {8'd0, b, r[12:11], r[5:0], c[5:0]}; endfunction
	task bad(input [8*28:1] what); begin viol = viol + 1; if (viol < 6) $display("  chip %m: %0s at %0t", what, $time); end endtask
	initial begin
		viol=0; refs=0; oe=0; v1=0; ready=0; chkref=0; inits=0; tref=-1e9; tany=-1e9; worst=0;
		for (i=0;i<4;i=i+1) begin open[i]=0; tact[i]=-1e9; tpre[i]=-1e9; end
	end
	always @(posedge sck) begin
		t = $realtime; v1 <= 0;
		if (chkref && ready && t - tref > worst) worst = t - tref;
		if (^cmd === 1'bx) bad("X on the command pins");
		case (cmd)
		3'b011: begin
			if (!ready) bad("ACTIVE before start-up ended");
			if (open[BA]) bad("ACTIVE to an open bank");
			if (t-tpre[BA] < TRP) bad("tRP"); if (t-tact[BA] < TRC) bad("tRC"); if (t-tref < TRFC) bad("tRFC");
			for (i=0;i<4;i=i+1) if (t-tact[i] < TRRD) bad("tRRD");
			open[BA]=1; row[BA]=A; tact[BA]=t;
		end
		3'b101, 3'b100: begin
			if (!open[BA]) bad("READ or WRITE to a closed bank");
			if (t-tact[BA] < TRCD) bad("tRCD");
			if (!A[10] && (!cmd[0] || !BA[1])) bad("no auto precharge");   // the ARM's lines close with their last READ
			if (cmd[0]) begin d1 <= mem[ix(BA,row[BA],A[8:0])]; v1 <= 1; tpre[BA] = t+TCK; end   // d1 stands for one clock, d2 for the one its data comes out in
			else begin
				if (^DQ === 1'bx) bad("write data not driven");
				if (!A[11]) mem[ix(BA,row[BA],A[8:0])][7:0]  = DQ[7:0];
				if (!A[12]) mem[ix(BA,row[BA],A[8:0])][15:8] = DQ[15:8];
				tpre[BA] = t+TWR;
			end
			if (tpre[BA] < tact[BA]+TRAS) tpre[BA] = tact[BA]+TRAS;
			open[BA] = !A[10];
		end
		3'b001: begin
			refs=refs+1; if (!ready) inits=inits+1;
			for (i=0;i<4;i=i+1) if (open[i] || t-tpre[i] < TRP) bad("refresh with a bank not precharged");
			if (t-tref < TRFC) bad("tRFC, refresh to refresh");
			tref=t;
		end
		3'b010: for (i=0;i<4;i=i+1) begin open[i]=0; tpre[i]=t; end
		3'b000: begin
			if (A !== 13'h220) bad("mode register value");
			if (t < 200000000.0) bad("mode register before 200 us");
			if (inits < 2) bad("mode register before 2 refreshes");
			if (t-tref < TRFC) bad("tRFC to the mode register");
			ready=1;
		end
		endcase
	end
	always @(posedge sck) begin
		d2 <= d1;
		if (v1) fork begin #(TOH) o=16'hxxxx; oe=1; #(TAC-TOH) o=d2; end join_none
		else #(TOH) oe=0;
	end
endmodule
