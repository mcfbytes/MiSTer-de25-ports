// SPDX-License-Identifier: GPL-3.0-or-later
// RAM.sv and KFSDRAM.sv as the DE25 build has them, on the strict chip model with the chip's clock at the phase of
// de25/core_mhz: every byte and word read back, no timing rule broken, eight refreshes before the mode register, and
// no refresh gap over the chip's average beyond the one de25/NOTES.md states. Run by tb/de25/pcxtega_sdram.sh.
`timescale 1ps/1ps
module pcxtega_sdram_tb;
parameter PS   = 16016;          // the chip clock's phase after clk_chipset, ps
parameter TCO  = 4000;           // FPGA register to pin
parameter TIN  = 2000;           // pin to FPGA register
parameter N    = 20000;          // bus cycles per CPU speed

reg clock = 0, chip = 0;
always #10000 clock = ~clock;
always @(clock) chip <= #(PS + TCO) clock;   // the clock leaves by a pin as the commands do

reg         reset = 1;
reg  [19:0] address = 0;
reg   [7:0] din = 0;
reg  [15:0] wdin = 0;
reg         rd_n = 1, wr_n = 1, nocmd = 1, wrd = 0, wwr = 0;
reg   [1:0] speed = 0;
reg   [6:0] map_ems[0:3];
wire  [7:0] q;
wire [15:0] wq;
wire        ready, sel_n, up;
wire [12:0] a, a_p;
wire  [1:0] ba, ba_p;
wire        cke, cs, ras, cas, we, ldqm, udqm, cs_p, ras_p, cas_p, we_p, ldqm_p, udqm_p;
wire [15:0] dqo, dqoe_n, dqo_p, dqoe_p;
wire [15:0] dq, dq_in;
assign #(TCO) {a_p, ba_p, cs_p, ras_p, cas_p, we_p, ldqm_p, udqm_p} = {a, ba, cs, ras, cas, we, ldqm, udqm};
assign #(TCO) dqo_p = dqo;
assign #(TCO) dqoe_p = dqoe_n;
genvar i;
generate for (i = 0; i < 16; i = i + 1) begin : pad
	assign dq[i] = dqoe_p[i] ? 1'bz : dqo_p[i];
end endgenerate
assign #(TIN) dq_in = dq;

RAM dut (.clock, .reset, .enable_sdram(1'b1), .initilized_sdram(up), .address, .internal_data_bus(din), .data_bus_out(q),
	.word_read_request(wrd), .word_write_request(wwr), .data_bus_in_word(wdin), .data_bus_out_word(wq),
	.memory_read_n(rd_n), .memory_write_n(wr_n), .no_command_state(nocmd), .memory_access_ready(ready),
	.ram_address_select_n(sel_n), .sdram_address(a), .sdram_cke(cke), .sdram_cs(cs), .sdram_ras(ras), .sdram_cas(cas),
	.sdram_we(we), .sdram_ba(ba), .sdram_dq_in(dq_in), .sdram_dq_out(dqo), .sdram_dq_io(dqoe_n), .sdram_ldqm(ldqm),
	.sdram_udqm(udqm), .map_ems, .ems_b1(1'b0), .ems_b2(1'b0), .ems_b3(1'b0), .ems_b4(1'b0), .umb_enabled(1'b1),
	.bios_protect_flag(3'b000), .wait_count_clk_en(1'b1), .clk_select(speed), .ram_read_wait_cycle(2'd0), .ram_write_wait_cycle(2'd0));
pcxtega_sdram_model #(.NO_TRAS_LOCKOUT(1), .COL_BITS(10), .XRET(0)) chip0 (.clk(chip), .a(a_p), .ba(ba_p), .ncs(cs_p),
	.nras(ras_p), .ncas(cas_p), .nwe(we_p), .dqml(ldqm_p), .dqmh(udqm_p), .dq);

// the refreshes, at the chip
integer n_ref = 0, before_mrs = 0, max_gap = 0;
time    t_last = 0;
reg     seen_mrs = 0;
always @(posedge chip) if (!cs_p) begin
	if ({ras_p, cas_p, we_p} == 3'b001) begin
		n_ref = n_ref + 1;
		if (!seen_mrs) before_mrs = before_mrs + 1;
		else if (t_last != 0 && $time - t_last > max_gap) max_gap = $time - t_last;
		t_last = $time;
	end
	if ({ras_p, cas_p, we_p} == 3'b000) seen_mrs = 1;
end

integer bad = 0, k, s, g, reads = 0, writes = 0;
reg [7:0] shadow [0:4095];
reg [4095:0] known = 0;
// 4 KB in four places, so that rows, banks' rows and column 511 are all met
function [19:0] where(input [11:0] x);
	where = {x[11] ? 4'h9 : 4'h0, x[10], 4'b0000, 1'b0, x[9:0]};
endfunction
task cycle(input rd, input word, input [11:0] x, input [15:0] d);
	begin
		@(negedge clock);
		address = where(x); din = d[7:0]; wdin = d; wrd = rd & word; wwr = !rd & word; nocmd = 0;
		if (rd) rd_n = 0; else wr_n = 0;
		g = 0; while (ready && g < 200) begin @(posedge clock); #1; g = g + 1; end
		g = 0; while (!ready && g < 500) begin @(posedge clock); #1; g = g + 1; end
		if (g >= 500) begin bad = bad + 1; $display("FAIL no answer at %05h", address); end
		repeat ($urandom % 3) @(negedge clock);
		if (rd) begin
			reads = reads + 1;
			if (word ? (known[x] && known[x | 12'd1] && wq !== {shadow[x | 12'd1], shadow[x]}) : (known[x] && q !== shadow[x])) begin
				bad = bad + 1;
				if (bad < 10) $display("FAIL %s read %05h: %h", word ? "word" : "byte", address, word ? wq : {8'h00, q});
			end
		end else begin
			writes = writes + 1;
			shadow[x] = d[7:0]; known[x] = 1;
			if (word) begin shadow[x | 12'd1] = d[15:8]; known[x | 12'd1] = 1; end
		end
		@(negedge clock);
		rd_n = 1; wr_n = 1; wrd = 0; wwr = 0; nocmd = 1;
		repeat (1 + $urandom % 4) @(negedge clock);
	end
endtask

reg [11:0] x;
reg        w;
initial begin
	for (k = 0; k < 4; k = k + 1) map_ems[k] = 0;
	repeat (10) @(negedge clock); reset = 0;
	g = 0; while (!up && g < 100000) begin @(negedge clock); g = g + 1; end
	if (!up) begin bad = bad + 1; $display("FAIL the controller never came up"); end
	for (s = 0; s < 4; s = s + 1) begin
		speed = s;
		for (k = 0; k < N; k = k + 1) begin
			w = $urandom; x = (k % 3 == 0) ? $urandom : x + 1;
			if (w) x[0] = 0;
			cycle($urandom % 5 > 1, w, x, $urandom);
		end
		repeat (20000) @(negedge clock);             // idle: the forced refresh alone
	end
	chip0.report("chip");
	k = chip0.v_setup + chip0.v_hold + chip0.v_trcd + chip0.v_trp + chip0.v_trp_ref + chip0.v_trc + chip0.v_trfc + chip0.v_trrd
		+ chip0.v_tras + chip0.v_noact + chip0.v_actopen + chip0.v_refopen + chip0.v_dqclash;
	$display("%0d reads, %0d writes; %0d refreshes, %0d before the mode register, longest gap %0d ns", reads, writes, n_ref, before_mrs, max_gap / 1000);
	if (before_mrs < 8) begin bad = bad + 1; $display("FAIL fewer than 8 refreshes at start-up"); end
	if (max_gap > 8_600_000) begin bad = bad + 1; $display("FAIL a refresh gap over 8.6 us"); end
	$display("pcxtega_sdram_tb: %s, phase %0d ps, %0d bad reads or answers, %0d rules broken", bad + k ? "FAIL" : "PASS", PS, bad, k);
	$finish;
end
endmodule
