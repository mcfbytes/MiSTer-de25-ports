// SPDX-License-Identifier: GPL-3.0-or-later
// The DE25 build's two RAMs that the DE10 clocks on two clocks, beside a model of the DE10's altsyncram
// (BIDIR_DUAL_PORT, outputs unregistered, a port reads its own new data). Run by ws_ram.sh.
//   eeprom   port A on clk_sys (eeprom.vhd: address and write from clk_sys registers), port B on clk_ram
//   sector   port A on clk_ram, port B on clk_sys (WonderSwan.sv's sector_buf)
// Here both ports run on clk_ram. A clk_sys port is compared where the core reads it: on clk_sys edges that find an
// address at least one whole clk_sys old. Earlier than that the new form is ahead of the old one.
`timescale 1ps/1ps

module ref_tdp #(parameter AW=8, DW=16)
(input clka, clkb, input [AW-1:0] aa, ab, input [DW-1:0] da, db, input wa, wb, output reg [DW-1:0] qa, qb);
reg [DW-1:0] m[0:2**AW-1];
always @(posedge clka) begin if(wa) m[aa] <= da; qa <= wa ? da : m[aa]; end
always @(posedge clkb) begin if(wb) m[ab] <= db; qb <= wb ? db : m[ab]; end
endmodule

module pair #(parameter AW=8, SYS_A=1)
(input clk_ram, clk_sys, input [31:0] n, output reg [31:0] errs, output reg [31:0] cmps);
reg  [AW-1:0] as=0, ar=0; reg [15:0] ds=0, dr=0; reg ws=0, wr=0;
wire [15:0] qs, qr, rs, rr;
reg  [1:0] age=0; reg [31:0] k=0; reg filled=0;
initial begin errs=0; cmps=0; end
generate if(SYS_A) begin : a
	a5_tdp  #(.ABITS(AW), .BYTES(1), .BSIZE(16)) d(.clock(clk_ram), .address_a(as), .data_a(ds), .wren_a(ws), .byteena_a(1'b1), .q_a(qs),
		.address_b(ar), .data_b(dr), .wren_b(wr), .byteena_b(1'b1), .q_b(qr));
	ref_tdp #(.AW(AW)) r(.clka(clk_sys), .clkb(clk_ram), .aa(as), .ab(ar), .da(ds), .db(dr), .wa(ws), .wb(wr), .qa(rs), .qb(rr));
end else begin : b
	a5_tdp  #(.ABITS(AW), .BYTES(1), .BSIZE(16)) d(.clock(clk_ram), .address_a(ar), .data_a(dr), .wren_a(wr), .byteena_a(1'b1), .q_a(qr),
		.address_b(as), .data_b(ds), .wren_b(ws), .byteena_b(1'b1), .q_b(qs));
	ref_tdp #(.AW(AW)) r(.clka(clk_ram), .clkb(clk_sys), .aa(ar), .ab(as), .da(dr), .db(ds), .wa(wr), .wb(ws), .qa(rr), .qb(rs));
end endgenerate

// phases of 4096 clk_sys: one side writes while the other rests, then both read; the core never does more
wire [1:0] phase = k[13:12];
always @(posedge clk_sys) begin
	k <= k+1; if(phase==3) filled <= 1;
	// not while the other side writes, nor just after: the two forms sample a word at different clocks then
	if(filled && age>=1 && !ws && phase!=1 && !(phase==2 && k[11:0]<8)) begin cmps <= cmps+1; if(qs!==rs) errs <= errs+1; end
	if(k[1:0]==0) begin as <= phase==0 && !filled ? k[AW+1:2] : $random; ds <= $random; ws <= phase==0; age <= 0; end
	else begin ws <= 0; if(~&age) age <= age+1; end
end
reg wr_d=0, cmp=0;
always @(posedge clk_ram) begin
	// the clk_ram port must be the same on every clock, bar a word the other side wrote in that clock
	cmp <= filled && phase!=0 && !(phase==1 && k[11:0]<8);
	if(cmp && qr!==rr) errs <= errs+1;
	ar <= $random; dr <= $random; wr <= (phase==1) && $random;
end
endmodule

module tb;
reg clk_ram=0, clk_sys=0; integer c=0;
always #4521 begin clk_ram=~clk_ram; if(clk_ram) begin c=(c==2)?0:c+1; if(c==0) clk_sys=1; else clk_sys=0; end end
wire [31:0] e0, e1, n0, n1;
pair #(.AW(10), .SYS_A(1)) eeprom(clk_ram, clk_sys, 32'd0, e0, n0);
pair #(.AW(8),  .SYS_A(0)) sector(clk_ram, clk_sys, 32'd0, e1, n1);
initial begin
	repeat(200000) @(posedge clk_sys);
	$display("eeprom: %0d reads compared, errors %0d; sector: %0d, errors %0d", n0, e0, n1, e1);
	if(e0==0 && e1==0 && n0>50000 && n1>50000) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
