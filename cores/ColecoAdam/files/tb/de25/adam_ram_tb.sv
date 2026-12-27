// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/adam_ram_a5.sv against upstream's rom, spramv, dpramv and bram (adam_ram.sh builds it, the originals renamed *_up).
// Random traffic, compared on every clock. A byte that one port reads while the other writes it is not compared.
`timescale 1ns/1ps
// The RAM block: like an Agilex 5 one it promises nothing on the clock after a write (~data here)
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? ~data_a : mem[address_a]; end
endmodule

module adam_ram_tb;
bit clk = 0; always #5 clk = ~clk;
int errors = 0, n = 0;
logic [8:0] aa = 0, ab = 0; logic [7:0] da = 0, db = 0; logic wa = 0, wb = 0;
wire  [7:0] s, su, ba, bau, bb, bbu, pa, pau, pb, pbu;
spramv    #(9)    s0 (.clock(clk), .wren(wa), .address(aa), .data(da), .q(s),  .cs(1'b1), .enable(1'b1));
spramv_up #(9)    s1 (.clock(clk), .wren(wa), .address(aa), .data(da), .q(su), .cs(1'b1), .enable(1'b1));
`define TWO .clock_a(clk), .wren_a(wa), .address_a(aa), .data_a(da), .clock_b(clk), .wren_b(wb), .address_b(ab), .data_b(db)
bram      #(8, 9) b0 (`TWO, .q_a(ba),  .q_b(bb),  .byteena_a(1'b1), .byteena_b(1'b1), .enable_a(1'b1), .enable_b(1'b1));
bram_up   #(8, 9) b1 (`TWO, .q_a(bau), .q_b(bbu), .byteena_a(1'b1), .byteena_b(1'b1), .enable_a(1'b1), .enable_b(1'b1));
dpramv    #(8, 9) p0 (`TWO, .q_a(pa),  .q_b(pb),  .byteena_a(1'b1), .byteena_b(1'b1), .ce_a(1'b1), .enable_b(1'b1));
dpramv_up #(8, 9) p1 (`TWO, .q_a(pau), .q_b(pbu), .byteena_a(1'b1), .byteena_b(1'b1), .ce_a(1'b1), .enable_b(1'b1));
// the three images, at the sizes ColecoAdam.sv gives
logic [14:0] ra = 0; wire [7:0] r0, r0u, r1, r1u, r2, r2u;
rom    #(.AW(13), .DW(8), .FN("rtl/bios.hex")) i0  (.clock(clk), .enable(1'b1), .address(ra[12:0]), .q(r0));
rom_up #(.AW(13), .DW(8), .FN("rtl/bios.hex")) i0u (.clock(clk), .enable(1'b1), .address(ra[12:0]), .q(r0u));
rom    #(15, 8, "rtl/writer.hex") i1  (.clock(clk), .enable(1'b1), .address(ra), .q(r1));
rom_up #(15, 8, "rtl/writer.hex") i1u (.clock(clk), .enable(1'b1), .address(ra), .q(r1u));
rom    #(14, 8, "rtl/eos.hex")    i2  (.clock(clk), .enable(1'b1), .address(ra[13:0]), .q(r2));
rom_up #(14, 8, "rtl/eos.hex")    i2u (.clock(clk), .enable(1'b1), .address(ra[13:0]), .q(r2u));

bit va, vb; int seen = 0;
initial begin
	@(posedge clk);
	for (int i = 0; i < 512; i++) begin #1 aa = 9'(i); da = 8'(i * 7); wa = 1; @(posedge clk); end      // fill both sides
	#1 wa = 0;
	repeat (100000) begin
		aa = 9'($urandom % 16); ab = 9'($urandom % 16); da = 8'($urandom); db = 8'($urandom); ra = ra + 1'd1;
		wa = $urandom % 3 == 0; wb = $urandom % 3 == 0 && !(wa && aa == ab);
		va = !(wb && aa == ab); vb = !(wa && aa == ab);
		@(posedge clk); #1 n++;
		if (s !== su || va && (ba !== bau || pa !== pau) || vb && (bb !== bbu || pb !== pbu)) errors++;
		if (r0 !== r0u || r1 !== r1u || r2 !== r2u) errors++;
		if (r0 != 0 && r1 != 0 && r2 != 0) seen++;                       // images that did not load read as 0 on both sides
	end
	$display("%s adam_ram: %0d clocks, %0d differences, ROM data on %0d", errors == 0 && seen > 1000 ? "PASS" : "FAIL", n, errors, seen);
	$finish;
end
endmodule
