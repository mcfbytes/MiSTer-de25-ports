// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tgfx_ram.sh: each RAM shape of de25/rtl/tgfx_ram_a5.vhd (dut_<case>) against Intel's altsyncram model set as
// rtl/dpram.vhd sets it, on random traffic with frequent address collisions. Skipped: the answers the DE10 leaves open.
`timescale 1ns/1ps

module ref_dp #(parameter AWA = 8, DWA = 8, AWB = 8, DWB = 8, INIT = "UNUSED") (
	input clk, input [AWA-1:0] aa, input [DWA-1:0] da, input wa, output [DWA-1:0] qa,
	input [AWB-1:0] ab, input [DWB-1:0] db, input wb, output [DWB-1:0] qb);
	altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
		.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"),
		.intended_device_family("Cyclone V"), .lpm_type("altsyncram"), .numwords_a(2**AWA), .numwords_b(2**AWB),
		.operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
		.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"),
		.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
		.init_file(INIT), .widthad_a(AWA), .widthad_b(AWB), .width_a(DWA), .width_b(DWB), .width_byteena_a(1),
		.width_byteena_b(1), .wrcontrol_wraddress_reg_b("CLOCK1"))
	r(.address_a(aa), .address_b(ab), .clock0(clk), .clock1(clk), .clocken0(1'b1), .clocken1(1'b1), .data_a(da),
	  .data_b(db), .wren_a(wa), .wren_b(wb), .q_a(qa), .q_b(qb));
endmodule

// WRA, WRB: writes in 8 clocks on each port. DIS: q while cs is low. GAP: port A's writes at least GAP clocks apart,
// and no compare on the two clocks after one, while the word is put back (the MB128 RAM).
module c_dp #(parameter string NAME = "", parameter AWA = 8, DWA = 8, AWB = 8, DWB = 8, WRA = 3, WRB = 2, CS = 0, GAP = 0, ALLB = 1) (
	input clk, input [31:0] NC,
	output reg [AWA-1:0] aa = 0, output reg [DWA-1:0] da = 0, output reg wa = 0, output reg csa = 1,
	output reg [AWB-1:0] ab = 0, output reg [DWB-1:0] db = 0, output reg wb = 0,
	input [DWA-1:0] qa_dut, qa_ref, input [DWB-1:0] qb_dut, qb_ref, output reg done = 0);
	localparam LB = AWA - AWB;
	reg poison [0:2**AWA-1];          // both ports wrote it in one clock: unknown until written again
	reg skipa = 0, skipb = 0;
	integer n = 0, i, since = 100, cmp = 0, nz = 0, skip = 0, err = 0;
	reg [31:0] hot = 0, r;
	wire we_a = wa & csa;
	initial for (i = 0; i < 2**AWA; i = i + 1) poison[i] = 0;
	always @(posedge clk) if (!done) begin
		n = n + 1;
		skipa = (wb && (aa >> LB) == ab) || (poison[aa] && !we_a);
		skipb = we_a && (aa >> LB) == ab;
		for (i = 0; i < 2**LB; i = i + 1) if (poison[(ab << LB) + i] && !wb) skipb = 1;
		if (we_a) poison[aa] = wb && (aa >> LB) == ab;
		if (wb) for (i = 0; i < 2**LB; i = i + 1) if (!(we_a && aa == (ab << LB) + i)) poison[(ab << LB) + i] = we_a && (aa >> LB) == ab && GAP != 0;
		since = we_a ? 0 : since + 1;
		if (GAP != 0 && since < 2) begin skipa = 1; skipb = 1; end
		if (n % 64 == 0) hot = $urandom;
		r = $urandom % 2 ? (hot << LB) + $urandom % (4 << LB) : $urandom; aa <= r;
		r = $urandom % 2 ? hot + $urandom % 4 : $urandom; ab <= r;
		da <= $urandom; db <= $urandom;
		csa <= !CS || $urandom % 4 != 0;
		wa <= $urandom % 8 < WRA && (GAP == 0 || since >= GAP);
		wb <= $urandom % 8 < WRB && (GAP == 0 || since >= GAP);
		if (GAP != 0 && since < GAP) wa <= 0;
	end
	always @(negedge clk) if (n > 1 && !done) begin
		if (skipa) skip = skip + 1;
		else begin
			cmp = cmp + 1; if (qa_ref != 0) nz = nz + 1;
			if (qa_dut !== qa_ref) begin err = err + 1; if (err < 6) $display("%s q_a clock %0d: got %h want %h", NAME, n, qa_dut, qa_ref); end
		end
		if (skipb) skip = skip + 1;
		else if (ALLB) begin
			cmp = cmp + 1; if (qb_ref != 0) nz = nz + 1;
			if (qb_dut !== qb_ref) begin err = err + 1; if (err < 6) $display("%s q_b clock %0d: got %h want %h", NAME, n, qb_dut, qb_ref); end
		end
		if (n >= NC) begin
			done <= 1;
			$display("%s %s: %0d compares (%0d not zero), %0d skipped, %0d wrong", err == 0 && nz > NC / 4 ? "PASS" : "FAIL", NAME, cmp, nz, skip, err);
		end
	end
endmodule

module tgfx_ram_tb;
	reg clk = 0;
	always #5 clk = ~clk;
	reg [31:0] N = 100000;
	initial void'($value$plusargs("n=%d", N));
	wire [8:0] done;
	always @(posedge clk) if (&done) $finish;

`define DP(IDX, CASE, NM, AW, DW, WA, WB, CSX, DIS, MIFP, AB) \
	wire [AW-1:0] CASE``_aa, CASE``_ab; wire [DW-1:0] CASE``_da, CASE``_db, CASE``_qa, CASE``_qb, CASE``_ra, CASE``_rb; \
	wire CASE``_wa, CASE``_wb, CASE``_cs; reg CASE``_x = 0; \
	c_dp #(.NAME(NM), .AWA(AW), .DWA(DW), .AWB(AW), .DWB(DW), .WRA(WA), .WRB(WB), .CS(CSX), .ALLB(AB)) CASE``_c(.clk(clk), .NC(N), \
		.aa(CASE``_aa), .da(CASE``_da), .wa(CASE``_wa), .csa(CASE``_cs), .ab(CASE``_ab), .db(CASE``_db), .wb(CASE``_wb), \
		.qa_dut(CASE``_qa), .qa_ref(CASE``_cs ? CASE``_ra : {DW{DIS}}), .qb_dut(CASE``_qb), .qb_ref(CASE``_rb), .done(done[IDX])); \
	dut_``CASE CASE``_d(.clock(clk), .address_a(CASE``_aa), .data_a(CASE``_da), .enable_a(1'b1), .wren_a(CASE``_wa), .q_a(CASE``_qa), \
		.cs_a(CASE``_cs), .address_b(CASE``_ab), .data_b(CASE``_db), .enable_b(1'b1), .wren_b(CASE``_wb), .q_b(CASE``_qb), .cs_b(1'b1)); \
	ref_dp #(.AWA(AW), .DWA(DW), .AWB(AW), .DWB(DW), .INIT(MIFP)) CASE``_r(.clk(clk), .aa(CASE``_aa), .da(CASE``_da), \
		.wa(CASE``_wa & CASE``_cs), .qa(CASE``_ra), .ab(CASE``_ab), .db(CASE``_db), .wb(CASE``_wb), .qb(CASE``_rb));

	`DP(0, vram, "vram",   15, 16, 3, 2, 1, 1'b0, "UNUSED", 1)
	`DP(1, ram, "ram",    15,  8, 3, 2, 0, 1'b1, "UNUSED", 1)
	`DP(2, sat, "sat",     8, 16, 3, 2, 0, 1'b1, "UNUSED", 1)
	`DP(3, sprbuf, "sprbuf",  9,  9, 3, 2, 0, 1'b1, "UNUSED", 1)
	`DP(4, adpcm, "adpcm",  17,  4, 3, 0, 0, 1'b1, "UNUSED", 0)
	`DP(5, colour, "colour",  9,  9, 1, 0, 0, 1'b1, "rtl/huc6260_palette_init.mif", 1)
	`DP(6, voltab, "voltab", 12, 24, 0, 0, 0, 1'b1, "rtl/HUC6280/voltab.mif", 1)

	wire [10:0] b_aa; wire [7:0] b_da, b_qa, b_ra; wire b_wa, b_cs, b_wb; wire [9:0] b_ab; wire [15:0] b_db, b_qb, b_rb;
	c_dp #(.NAME("backram"), .AWA(11), .DWA(8), .AWB(10), .DWB(16)) b_c(.clk(clk), .NC(N), .aa(b_aa), .da(b_da), .wa(b_wa), .csa(b_cs),
		.ab(b_ab), .db(b_db), .wb(b_wb), .qa_dut(b_qa), .qa_ref(b_ra), .qb_dut(b_qb), .qb_ref(b_rb), .done(done[7]));
	dut_backram b_d(.clock0(clk), .clock1(clk), .address_a(b_aa), .data_a(b_da), .enable_a(1'b1), .wren_a(b_wa), .q_a(b_qa), .cs_a(1'b1),
		.address_b(b_ab), .data_b(b_db), .enable_b(1'b1), .wren_b(b_wb), .q_b(b_qb), .cs_b(1'b1));
	ref_dp #(.AWA(11), .DWA(8), .AWB(10), .DWB(16)) b_r(.clk(clk), .aa(b_aa), .da(b_da), .wa(b_wa), .qa(b_ra), .ab(b_ab), .db(b_db), .wb(b_wb), .qb(b_rb));

	// the MB128 RAM with ports as rtl/mb128.sv uses them: a write on port A, then its address steps one clock later
	wire [19:0] m_aa; wire m_da, m_qa, m_ra; wire m_wa, m_cs, m_wb; wire [15:0] m_ab, m_db, m_qb, m_rb;
	c_dp #(.NAME("mb128"), .AWA(20), .DWA(1), .AWB(16), .DWB(16), .GAP(3)) m_c(.clk(clk), .NC(N), .aa(m_aa), .da(m_da), .wa(m_wa), .csa(m_cs),
		.ab(m_ab), .db(m_db), .wb(m_wb), .qa_dut(m_qa), .qa_ref(m_ra), .qb_dut(m_qb), .qb_ref(m_rb), .done(done[8]));
	dut_mb128 m_d(.clock0(clk), .clock1(clk), .address_a(m_aa), .data_a(m_da), .enable_a(1'b1), .wren_a(m_wa), .q_a(m_qa), .cs_a(1'b1),
		.address_b(m_ab), .data_b(m_db), .enable_b(1'b1), .wren_b(m_wb), .q_b(m_qb), .cs_b(1'b1));
	ref_dp #(.AWA(20), .DWA(1), .AWB(16), .DWB(16)) m_r(.clk(clk), .aa(m_aa), .da(m_da), .wa(m_wa), .qa(m_ra), .ab(m_ab), .db(m_db), .wb(m_wb), .qb(m_rb));
endmodule
