// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/*_sdram.sh: snk_sdram_a5 on a strict IS42VM16320G beside rtl/mem/sdram.vhd (a GHDL netlist) on a chip that keeps no limits. Both get the same
// requests; ack, valid and q must agree on every clock from the end of the start-up on, and every word read must be the one written.
`timescale 1ps/1ps
module snk_sdram_tb;
`ifndef RW
`define RW 5
`endif
int unsigned PH = 6000, CP = 7000, DC = 3000, DO = 3000, DI = 1000, N = 100000, SEED = 1, MODE = 0;   // clock phases; pads: clock out, commands out, data in
localparam int H = 6944;
reg clk = 0, ck = 0, cap = 0, ck10 = 0, cap10 = 0;
initial forever begin clk = 1; #H clk = 0; #H; end
initial begin #1; void'($value$plusargs("PH=%d", PH)); #(PH - 1); forever begin ck = 1; #H ck = 0; #H; end end
initial begin #1; void'($value$plusargs("CP=%d", CP)); #(CP - 1); forever begin cap = 1; #H cap = 0; #H; end end
initial begin #9376; forever begin ck10 = 1; #H ck10 = 0; #H; end end
initial begin #5555; forever begin cap10 = 1; #H cap10 = 0; #H; end end
reg rst = 1, rst10 = 1;
reg [22:0] addr = 0; reg [31:0] data = 0; reg we = 0, req = 0;
wire ack, valid, ack10, valid10; wire [31:0] q, q10;
wire [12:0] A, A10; wire [1:0] BA, BA10; wire CKE, CS, RAS, CAS, WE, ML, MH, CKE10, CS10, RAS10, CAS10, WE10; wire [15:0] DQ, DQ10;

snk_sdram_a5 #(.READ_WAIT(`RW)) dut(.reset(rst), .clk(clk), .cap_clk(cap), .addr, .data, .we, .req, .ack, .valid, .q, .sdram_a(A), .sdram_ba(BA), .sdram_dq(DQ),
	.sdram_cke(CKE), .sdram_cs_n(CS), .sdram_ras_n(RAS), .sdram_cas_n(CAS), .sdram_we_n(WE), .sdram_dqml(ML), .sdram_dqmh(MH));
// the pads
wire ckp; wire [22:0] cp; wire [15:0] dqp; wire oep; wire [15:0] cho, cho_d; wire choe, choe_d;
reg ckp_r = 0; reg [22:0] cp_r = 23'h0B8000; reg [16:0] dp_r = 0; reg [16:0] ci_r = 0;
always @(ck) ckp_r <= #(DC) ck;
always @(A, BA, CKE, CS, RAS, CAS, WE, MH, ML) cp_r <= #(DO) {MH, ML, CKE, CS, RAS, CAS, WE, BA, A};
always @(dut.dq_out, dut.dq_oe) dp_r <= #(DO) {dut.dq_oe[0], dut.dq_out};
always @(cho, choe) ci_r <= #(DI) {choe, cho};
assign DQ = (ci_r[16] && !dut.dq_oe[0]) ? ci_r[15:0] : 16'hzzzz;
snk_sdram_model chip(.clk_pin(ckp_r), .cke(cp_r[19]), .cs_n(cp_r[18]), .ras_n(cp_r[17]), .cas_n(cp_r[16]), .we_n(cp_r[15]), .ba(cp_r[14:13]), .a(cp_r[12:0]), .dqm(cp_r[21:20]),
	.dq_i(dp_r[15:0]), .dq_i_oe(dp_r[16]), .dq_o(cho), .dq_o_oe(choe));

sdram_de10 ref_(.reset(rst10), .clk(clk),
`ifdef CAPTURE
	.capture_clk(cap10),
`endif
	.addr, .data, .we, .req, .ack(ack10), .valid(valid10), .q(q10), .sdram_a(A10), .sdram_ba(BA10), .sdram_dq(DQ10),
	.sdram_cke(CKE10), .sdram_cs_n(CS10), .sdram_ras_n(RAS10), .sdram_cas_n(CAS10), .sdram_we_n(WE10), .sdram_dqml(), .sdram_dqmh());
wire [15:0] cho10; wire choe10;
wire oe10 = `REFOE;
assign DQ10 = (choe10 && !oe10) ? cho10 : 16'hzzzz;
snk_sdram_model #(.STRICT(0), .DI(4000)) chip10(.clk_pin(ck10), .cke(CKE10), .cs_n(CS10), .ras_n(RAS10), .cas_n(CAS10), .we_n(WE10), .ba(BA10), .a(A10), .dqm(2'b00),
	.dq_i(DQ10), .dq_i_oe(oe10), .dq_o(cho10), .dq_o_oe(choe10));

int unsigned wrong = 0, seen = 0, acks = 0, same = 0; reg go = 0, pend = 0;
reg [31:0] mem_ [0:4095]; reg has [0:4095]; reg [31:0] want, want_q; reg check = 0, check_q = 0;
task automatic fail(input string s); wrong++; if (wrong < 8) $display("FAIL %s at %0t", s, $time); endtask
// the second chip's select is the inverse of the first's: it must see NOPs only
always @(posedge clk) if (CS && !(RAS && CAS && WE)) fail("a command to the second chip");
always @(posedge clk) if (go) begin
	same <= same + 1;
	if (ack != ack10) fail("ack"); if (valid != valid10) fail("valid"); if (valid && q != q10) fail("q");
	if (ack) acks <= acks + 1;
	if (valid) begin seen <= seen + 1; if (!pend) fail("a word nobody asked for"); if (check_q && q != want_q) fail("a wrong word"); pend <= 0; end
	if (ack && !we) begin pend <= 1; want_q <= want; check_q <= check; end
end
initial begin int k; reg [11:0] x;
	void'($value$plusargs("DC=%d", DC)); void'($value$plusargs("DO=%d", DO)); void'($value$plusargs("DI=%d", DI)); void'($value$plusargs("N=%d", N));
	void'($value$plusargs("SEED=%d", SEED)); void'($value$plusargs("MODE=%d", MODE)); void'($urandom(SEED));
	for (int i = 0; i < 4096; i++) has[i] = 0;
	repeat (20) @(posedge clk); rst <= 0; repeat (38) @(posedge clk); rst10 <= 0;
	repeat (14413) @(posedge clk); #1 go = 1;
	for (int n = 0; n < N; n++) begin
		x = $urandom; we <= !has[x] || ($urandom % 4 == 0); #1;
		addr <= {5'd0, x[11:6], 3'd0, x[5:0], 3'd0} ; data <= $urandom; req <= 1;
		#1 want = mem_[x]; check = has[x];
		do @(posedge clk); while (!ack);
		if (we) begin mem_[x] = data; has[x] = 1; end
		#1;
		// MODE 0: anything; 1: never a pause; 2: long pauses, so that refreshes start from IDLE
		k = MODE == 1 ? 0 : MODE == 2 ? $urandom % 700 : ($urandom % 3 == 0) ? $urandom % 30 : 0;
		if (k != 0 || (!we && MODE != 1)) begin req <= 0; if (!we && MODE != 1) while (!valid) @(posedge clk); repeat (k) @(posedge clk); #1; end
	end
	req <= 0; repeat (20) @(posedge clk);
	if (chip.errors != 0) wrong += chip.errors;
	$display("%s snk_sdram: %0d requests, %0d words read, %0d clocks alike, %0d refreshes, longest gap %0d ns, chip errors %0d, wrong %0d",
		wrong == 0 ? "PASS" : "FAIL", acks, seen, same, chip.refreshes, chip.worst_ref / 1000, chip.errors, wrong);
	$finish;
end
endmodule
