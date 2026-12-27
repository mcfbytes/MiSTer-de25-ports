// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.v under MISTER_DE25 on a strict chip at pin level, in the core's slots: a request each 4 clk_sys clocks, its
// byte taken at the slot's last edge, as fpga64_sid_iec.vhd does; a refresh each 4 us; and a second start-up mid-run.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module c64_sdram_tb;
parameter integer T = 15860, P = 11800;              // clk64's period; the SDRAM clock's phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk64's; pin to register
parameter integer SLOTS = 40000, SEED = 1, T_AC = 8000;   // T_AC: the chip's limit at CL2

// `pre`: two SDRAM clocks before clk64's first edge, so that the chip sees the pins' power-up level
reg clk = 0, clk_sys = 0, sdclk = 0, pre = 0;
initial begin repeat (4) #(T/2) pre = ~pre; forever #(T/2) clk = ~clk; end
always @(posedge clk) clk_sys <= ~clk_sys;           // each clk_sys edge is one of clk64's, as from the PLL
always @(clk, pre) sdclk <= #(P + DC) clk | pre;

reg         init = 1, refresh = 0, ce = 0, we = 0;
reg  [24:0] addr = 0;
reg   [7:0] din = 0;
wire  [7:0] dout;
wire        ready, parked;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA, DQM; wire nCS, nWE, nRAS, nCAS;
sdram dut(.sd_addr(A), .sd_data(dqf), .sd_ba(BA), .sd_cs(nCS), .sd_we(nWE), .sd_ras(nRAS), .sd_cas(nCAS), .sd_clk(),
	.sd_dqm(DQM), .init(init), .clk(clk), .clk_ph(clk), .ready(ready), .parked(parked), .addr(addr), .din(din), .dout(dout),
	.refresh(refresh), .ce(ce), .we(we));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQM) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) DQM; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
initial #1 begin   // the power-up level, which makes no event
	A_p = A; BA_p = BA; DQM_p = DQM; {nCS_p, nWE_p, nRAS_p, nCAS_p} = {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
c64_sdram_model #(.T_AC(T_AC), .REF_GAP(7800000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;

function [15:0] pat(input [19:0] i); pat = i[15:0] * 16'd40503 ^ {i[19:16], 12'h5a3}; endfunction
reg [7:0] shadow [0:(1<<21)-1];   // {byte, the chip's word}
integer i, bad = 0, clash = 0, reads = 0, writes = 0, seed = SEED, s, k, hold;
initial for (i = 0; i < (1 << 20); i = i + 1) begin
	chip.mem[i] = pat(i); {shadow[i + (1 << 20)], shadow[i]} = pat(i);
end
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;
task automatic fail(input string m); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", m, $time);
end endtask

// {addr[23], addr[22:21], addr[16:8], addr[7:0]} is the model's word; addr[24] its byte. Few places, so they repeat.
function [20:0] key(input [24:0] a); key = {a[24:21], a[16:0]}; endfunction
initial begin
	#(5 * T + 777) init = 0;
	wait (ready);
	for (s = 0; s < SLOTS; s = s + 1) begin
		@(posedge clk_sys); #1;
		if (s == SLOTS / 2) begin   // a clock switch's lock loss: the last slot's access runs out, then the start-up again
			chip.gapcheck = 0; init = 1;
			wait (parked); repeat (50) @(posedge clk);
			if (!parked || ready) fail("not parked");
			#777 init = 0;
			wait (ready); @(posedge clk_sys); #1;
			chip.t_ref = $time; chip.gapcheck = 1;
		end
		k = $unsigned($random(seed)) % 8; hold = 1 + $unsigned($random(seed)) % 3;
		if (s % 32 == 0) refresh = 1;
		else if (k < 7) begin
			addr = {$random(seed)} & 25'h1E1071F; din = $random(seed); we = (k < 3); ce = 1;
			if (we) begin writes = writes + 1; shadow[key(addr)] = din; end
		end
		for (i = 1; i < 4; i = i + 1) begin
			@(posedge clk_sys); #1;
			refresh = 0;
			if (i == hold) begin ce = 0; end
		end
		if (k < 7 && s % 32 != 0 && !we) begin
			// the edge that ends the slot takes the byte: sampled just before it
			@(posedge clk); #(T - 200);
			reads = reads + 1;
			if (dout !== shadow[key(addr)]) fail($sformatf("read %h: %h, wanted %h", addr, dout, shadow[key(addr)]));
		end
	end
	repeat (20) @(posedge clk);
	for (i = 0; i < (1 << 20); i = i + 1) if (chip.mem[i] !== {shadow[i + (1 << 20)], shadow[i]}) begin
		fail($sformatf("word %h is %h", i, chip.mem[i])); i = 1 << 20;
	end
	if (bad == 0 && chip.errors == 0 && clash == 0 && reads > SLOTS / 8 && writes > SLOTS / 8)
		$display("PASS T %0d P %0d DC %0d DI %0d: %0d reads, %0d writes, longest refresh gap %0d ns", T, P, DC, DI, reads, writes, chip.worst / 1000);
	else $display("FAIL T %0d P %0d DC %0d DI %0d: %0d bad, chip %0d, clash %0d, %0d reads, %0d writes", T, P, DC, DI, bad, chip.errors, clash, reads, writes);
	$finish;
end
initial begin #(64'd10 * SLOTS * T); #(64'd60000 * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
