// SPDX-License-Identifier: GPL-3.0-or-later
// A savestate saved to and loaded from a DDR port as slow as this board's: rtl/snap_ss.v and rtl/ddram.sv, one word at a time.
// The port model holds BUSY at random between commands, never while its one read is out (de25/NOTES.md, "Memories").
`timescale 1ns/1ns
module oric_ss_tb;
parameter LMIN = 20, LVAR = 200;
localparam TOTAL = 82204;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, save = 0, load = 0, halted = 0;
reg [1:0] slot = 0;
wire halt, umwe, sact, lact, fcwe, sewe, lstart, inforq;
wire [3:0] ayad; wire [2:0] um; wire [15:0] sra; wire [17:0] fca, se; wire [7:0] fcd, info;
wire [27:1] da; wire [63:0] ddin, ddout; wire dreq, drnw, drdy; wire [7:0] dbe;
reg [7:0] ram[0:65535], fc[0:196607]; reg [15:0] sra_r; reg [7:0] ram_q;
wire [136:0] via = {9'h155, {16{8'hA7}}};
wire [63:0] regs = 64'hC123_01F0_A5_33_22_11;
always @(posedge clk) begin sra_r <= sra; ram_q <= ram[sra_r]; if (fcwe) fc[fca] <= fcd; halted <= halt & ($urandom % 40 == 0 | halted); end
snap_ss ss(.clk_sys(clk), .reset(reset), .save_req(save), .load_req(load), .req_slot(slot), .allow(1'b1), .save_halt(halt), .cpu_halted(halted),
	.cpu_regs(regs), .via_q(via), .ay_rd_addr(ayad), .ay_rd_q({4'h5, ayad}), .ay_creg_q(4'd7), .ay_env_q(4'd9), .ula_mode_q(3'd6), .rom_sel_q(2'd0),
	.ula_mode_we(umwe), .ula_mode(um), .save_active(sact), .save_ram_addr(sra), .ram_q(ram_q), .load_active(lact), .fc_addr(fca), .fc_data(fcd), .fc_we(fcwe),
	.snap_end_set(se), .snap_end_we(sewe), .loader_start(lstart), .ddr_addr(da), .ddr_din(ddin), .ddr_dout(ddout), .ddr_req(dreq), .ddr_rnw(drnw), .ddr_be(dbe), .ddr_ready(drdy),
	.ss_info(info), .ss_info_req(inforq));
reg busy = 0, rdy = 0; reg [63:0] dout = 0;
wire [7:0] bc, be; wire [28:0] addr; wire [63:0] din; wire rd, we;
ddram dd(.DDRAM_CLK(clk), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(addr), .DDRAM_DOUT(dout), .DDRAM_DOUT_READY(rdy), .DDRAM_RD(rd), .DDRAM_DIN(din), .DDRAM_BE(be), .DDRAM_WE(we),
	.ch1_addr(da), .ch1_dout(ddout), .ch1_din(ddin), .ch1_req(dreq), .ch1_rnw(drnw), .ch1_be(dbe), .ch1_ready(drdy));

// 8 MB at core address 3E00_0000, four slots of 2 MB, 64-bit words
reg [63:0] mem[0:1048575];
integer errs = 0, lat = 0, wrs = 0, rds = 0, i;
reg [28:0] ra;
always @(posedge clk) begin
	rdy <= 0;
	busy <= lat == 0 && !(rd && !busy) && ($urandom % 5 == 0);
	if (!busy && (rd | we)) begin
		if (addr[28:20] != 9'h07C || bc != 1 || be != 8'hFF) begin errs = errs + 1; $display("FAIL address %h burst %0d be %h", {addr, 3'd0}, bc, be); end
		if (lat != 0) begin errs = errs + 1; $display("FAIL a command with a read out"); end
		if (we) begin mem[addr[19:0]] <= din; wrs = wrs + 1; end
		else begin ra <= addr; rds = rds + 1; lat <= LMIN + $urandom % LVAR; end
	end
	if (lat == 1) begin dout <= mem[ra[19:0]]; rdy <= 1; end
	if (lat != 0) lat <= lat - 1;
end
reg [7:0] inf; reg [17:0] sev; reg ls, ums;
always @(posedge clk) begin if (inforq) inf <= info; if (sewe) sev <= se; if (lstart) ls <= 1; if (umwe && um == 6) ums <= 1; end
task go(input s, input [1:0] n);
	begin @(posedge clk); inf <= 0; ls <= 0; ums <= 0; slot <= n; if (s) save <= 1; else load <= 1; @(posedge clk); save <= 0; load <= 0; wait (inf != 0); repeat (20) @(posedge clk); end
endtask
task want(input ok, input [255:0] what); if (!ok) begin errs = errs + 1; $display("FAIL %0s", what); end endtask
function [7:0] file(input integer n); file = mem[20'h80001 + (n >> 3)][8*(n & 7) +: 8]; endfunction   // slot 2, after its header
initial begin
	for (i = 0; i < 65536; i = i + 1) ram[i] = i*7 + (i >> 8);
	for (i = 0; i < 196608; i = i + 1) fc[i] = 8'hEE;
	mem[20'h40000] = 0; mem[20'h80000] = 64'd41;
	repeat (10) @(posedge clk); reset <= 0;
	go(0, 1); want(inf == 9 && !ls, "an empty slot loaded");
	wrs = 0; rds = 0;
	go(1, 2);
	want(inf == 3, "message after a save"); want(ums === 1, "the video mode was not put back");
	want(wrs == TOTAL/8 + 2 && rds == 1, "number of words of a save");
	want(mem[20'h80000] == {32'd20551, 32'd42}, "header");
	want({file(0), file(1), file(2), file(7)} == {"OSN", 8'd21} && {file(29), file(30), file(31), file(32)} == "DATA", "block names");
	for (i = 0; i < 65536; i = i + 1) if (file(37 + i) !== ram[i]) begin errs = errs + 1; if (errs < 5) $display("FAIL RAM byte %h: %h", i, file(37 + i)); end
	go(0, 2);
	want(inf == 7 && ls === 1 && sev == TOTAL - 1, "end of a load");
	want(rds == 1 + 1 + (TOTAL + 7)/8, "number of words of a load");
	for (i = 0; i < TOTAL; i = i + 1) if (fc[i] !== file(i)) begin errs = errs + 1; if (errs < 5) $display("FAIL file byte %0d: %h, %h", i, fc[i], file(i)); end
	want(fc[TOTAL] == 8'hEE, "wrote behind the end");
	if (errs == 0) $display("PASS a save of %0d words and a load of %0d", wrs, rds - 1); else $display("FAIL %0d errors", errs);
	$finish;
end
initial begin #200_000_000; $display("FAIL no end"); $finish; end
endmodule
