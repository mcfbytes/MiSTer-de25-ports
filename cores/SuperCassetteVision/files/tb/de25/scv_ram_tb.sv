// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/scv_ram_a5.sv against the DE10 text of each RAM it replaces, on every clock (tb/de25/scv_ram.sh).
// The references are upstream's always blocks (dpram.sv port 1, upd7801.sv wram, epochtv1.sv olb_row) as written there.
// Built with SCV_A5_RDW_BAD, so a lane read in the clock that writes it returns wrong data from the array.
`timescale 1ns/1ps

module scv_ram_tb;

reg clk = 0;
always #5 clk = ~clk;

integer n = 200000, errs = 0, t = 0, reads = 0, writes = 0;
reg [31:0] seed = 32'h5C0F_1984;

// inputs move just after the rising edge, as registers on clk do; few addresses, so reads meet fresh writes
reg        en = 0, we = 0;
reg  [3:0] la = 0;
reg  [7:0] lwe = 0;
reg [31:0] d = 0;

// video RAM: every clock equal
wire [7:0] v_q;
`ifdef SCV_RAM_FAULT_VRAM
scv_a5_vram #(.AW(4), .DW(8)) v_dut(.clk(clk), .en(1'b1), .we(we), .a(la), .d(d[7:0]), .q(v_q));
`else
scv_a5_vram #(.AW(4), .DW(8)) v_dut(.clk(clk), .en(en), .we(we), .a(la), .d(d[7:0]), .q(v_q));
`endif
reg [7:0] v_mem [0:15], v_d;
wire nCE = ~en, nWE = ~we, nOE = we;
always @(posedge clk) begin
	if (~(nCE | nOE)) v_d <= v_mem[la];
	if (~(nCE | nWE)) v_mem[la] <= d[7:0];
end

// CPU internal RAM: written on the falling edge upstream; every clock equal
wire [7:0] w_q;
`ifdef SCV_RAM_FAULT_WRAM
scv_a5_spram #(.AW(4), .DW(8), .LANES(1), .ZERO(1)) w_dut(.clk(clk), .a(la), .we(en & we), .d(d[7:0]), .q(w_q));
`else
scv_a5_wram #(.AW(4), .DW(8)) w_dut(.clk(clk), .a(la), .we(en & we), .d(d[7:0]), .q(w_q));
`endif
reg [7:0] w_mem [0:15], w_d;
always @(posedge clk) w_d <= w_mem[la];
always @(negedge clk) if (en & we) w_mem[la] <= d[7:0];

// lanes: equal but for a lane written in the clock of the read
wire [31:0] l_q;
reg  [31:0] l_mem [0:15], l_d;
reg   [7:0] lwe_q = 0;
scv_a5_spram #(.AW(4), .DW(32), .LANES(8)) l_dut(.clk(clk), .a(la), .we(lwe), .d(d), .q(l_q));
integer i;
always @(posedge clk) begin
	l_d <= l_mem[la];
	for (i = 0; i < 8; i = i + 1) if (lwe[i]) l_mem[la][i*4 +: 4] <= d[i*4 +: 4];
	lwe_q <= lwe;
end

integer k;
initial begin
	if ($value$plusargs("n=%d", n)) ;
	if ($value$plusargs("seed=%d", seed)) ;
	for (k = 0; k < 16; k = k + 1) w_mem[k] = 0;
	// write every word first: the other arrays start unknown on both sides
	for (k = 0; k < 16; k = k + 1) begin
		@(posedge clk); #1 en = 1; we = 1; la = k[3:0]; lwe = 8'hFF; d = $random(seed);
	end
	@(posedge clk); #1 we = 0; lwe = 0;
	repeat (3) @(posedge clk);
	for (t = 0; t < n; t = t + 1) begin
		#1;
		if ($random(seed) & 1) la = $random(seed);
		en  = |($random(seed) & 3);
		we  = $random(seed);
		lwe = $random(seed) & $random(seed);
		d   = $random(seed);
		@(posedge clk); #3;   // before the next falling edge
		if (en & we) writes = writes + 1;
		if (en & ~we) reads = reads + 1;
		if (v_q !== v_d) begin errs = errs + 1; if (errs < 10) $display("FAIL vram t=%0d %h, DE10 %h", t, v_q, v_d); end
		if (w_q !== w_d) begin errs = errs + 1; if (errs < 10) $display("FAIL wram t=%0d %h, DE10 %h", t, w_q, w_d); end
		for (k = 0; k < 8; k = k + 1) if (!lwe_q[k]) begin
			if (l_q[k*4 +: 4] !== l_d[k*4 +: 4]) begin
				errs = errs + 1;
				if (errs < 10) $display("FAIL lane %0d t=%0d %h, DE10 %h", k, t, l_q, l_d);
			end
		end
	end
	if (reads < n/4 || writes < n/4) begin errs = errs + 1; $display("FAIL too few accesses: %0d reads, %0d writes", reads, writes); end
	$display("%s scv_ram: %0d clocks, %0d reads, %0d writes, %0d errors", errs ? "FAIL" : "PASS", n, reads, writes, errs);
	$finish;
end

endmodule
