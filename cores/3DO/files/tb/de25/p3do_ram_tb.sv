// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_ram_tb.sv -- bench of the 3DO core's RAM forms and divider (p3do_ram.sh)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================


// Each DUT runs beside a model of the DE10's megafunction written here. A read is compared only where the DE10's answer
// is defined: not at a word the other port writes at the same edge.
`timescale 1ns/1ps
module p3do_ram_tb;

parameter integer N = 200000;
integer errors = 0, checks = 0;
reg     fw_done = 0, div_done = 0;
integer held = 0;

reg sclk = 0, clk = 0;
initial forever begin sclk = 1; clk = ~clk; #5; sclk = 0; #5; end   // clk is sclk / 2, in phase

task automatic bad(input string what, input reg [255:0] got, input reg [255:0] want);
	errors++;
	if (errors < 20) $display("FAIL %s at %0t: %h, expected %h", what, $time, got, want);
endtask

// ---- VRAM_MEM, one of each form: 16-bit port on clk, 256-bit port on sclk ----
genvar g;
generate for (g = 0; g < 2; g++) begin : vm
	localparam AW = g ? 14 : 15;       // packed, byte lanes
	reg  [AW-1:0] a = 0;
	reg    [15:0] d = 0;
	reg     [1:0] we = 0;
	wire   [15:0] q;
	reg  [AW-1:4] sa = 0;
	reg   [255:0] sd = 0;
	reg           swe = 0;
	wire  [255:0] sq;
	VRAM_MEM #(AW) dut (.CLK(clk), .ADDR(a), .DATA(d), .WREN(we), .Q(q), .SCLK(sclk), .SADDR(sa), .SDATA(sd), .SWREN(swe), .SQ(sq));
	reg [15:0] m [0:2**AW-1];
	reg [15:0] mq = 0;
	reg        mq_ok = 0;
	reg [255:0] msq = 0;
	reg         msq_ok = 0;
	reg [255:0] row;
	reg         clash;
	integer i;
	initial for (i = 0; i < 2**AW; i++) m[i] = 0;
	// the model: port A acts at clk's edge, port B at every edge of sclk
	always @(posedge sclk) begin : model
		reg at_clk;
		at_clk = clk;                  // clk has just risen with this edge
		clash = at_clk && swe && sa == a[AW-1:4];
		for (int k = 0; k < 16; k++) row[k*16 +: 16] = m[{sa, k[3:0]}];
		if (checks > 0) begin
			if (at_clk && mq_ok && q !== mq) bad("VRAM_MEM Q", q, mq);
			if (msq_ok && sq !== msq) bad("VRAM_MEM SQ", sq, msq);
		end
		checks++;
		msq    <= swe ? sd : row;
		msq_ok <= !(at_clk && |we && sa == a[AW-1:4]);
		if (at_clk) begin
			mq    <= {we[1] ? d[15:8] : m[a][15:8], we[0] ? d[7:0] : m[a][7:0]};
			mq_ok <= !clash;
			if (we[1] && !clash) m[a][15:8] <= d[15:8];
			if (we[0] && !clash) m[a][7:0]  <= d[7:0];
		end
		if (swe) for (int k = 0; k < 16; k++) m[{sa, k[3:0]}] <= sd[k*16 +: 16];
	end
	// few addresses, so that the ports meet; no write of both at one edge (undefined on both boards)
	always @(posedge clk) begin
		a  <= {{(AW-7){1'b0}}, 7'($urandom)};
		d  <= 16'($urandom);
		we <= ($urandom % 3 == 0) ? 2'($urandom) : 2'b00;
	end
	always @(posedge sclk) begin
		sa  <= {{(AW-7){1'b0}}, 3'($urandom)};
		for (int k = 0; k < 8; k++) sd[k*32 +: 32] <= $urandom;
		// only at the edge between two of clk's: the one port A reads at
		swe <= ($urandom % 4 == 0) && clk;
	end
end endgenerate

// ---- VRAM_FW: single clears after a look-up of the same or of another word, bursts of clears, sets ----
reg  [17:1] fa = 0;
reg         fclr = 0, fbl = 0;
wire        fq, fhold;
reg  [17:5] fb = 0;
reg         fset = 0;
reg  [15:0] fbd = 16'hFFFF;
VRAM_FW #(18) fw (.CLK(sclk), .ADDR1(fa), .WREN1(fclr), .BLIND1(fbl), .Q1(fq), .HOLD(fhold), .ADDR2(fb), .DATA2(fbd), .WREN2(fset));
reg         fm [0:131071];
initial begin : fw_test
	integer i, k, w;
	reg [17:1] x;
	for (i = 0; i < 131072; i++) fm[i] = 0;
	repeat (4) @(posedge sclk);
	#1;                                // inputs move 1 ns after the edge, so that blocking assignments cannot race
	for (k = 0; k < N/20; k++) begin
		w = $urandom % 6;
		if (w == 0) begin              // set a word
			fb = 13'($urandom % 4); fset = 1; @(posedge sclk); #1;
			for (i = 0; i < 16; i++) fm[{fb, i[3:0]}] = 1;
			fset = 0;
		end
		else if (w == 1) begin         // a burst: 128 clears from a multiple of 128, some clocks apart
			x = {13'($urandom % 4), 4'd0}; x[7:1] = 0;
			for (i = 0; i < 128; i++) begin
				fa = x + 17'(i); fclr = 1; fbl = 1; @(posedge sclk); #1; fm[x + 17'(i)] = 0; fclr = 0;
				if ($urandom % 4 == 0) begin @(posedge sclk); #1; end
			end
			fbl = 0;
		end
		else begin                     // look a bit up, clear that one or another, look one up again
			fa = 17'($urandom % 64); @(posedge sclk); #1; checks++;
			if (fq !== fm[fa]) bad("VRAM_FW look-up", fq, fm[fa]);
			if (w == 2) fa = 17'($urandom % 64);
			fclr = 1; @(posedge sclk); #1; fm[fa] = 0; fclr = 0;
			fa = 17'($urandom % 64); @(posedge sclk); #1;
			if (fhold) held++;
			while (fhold) begin @(posedge sclk); #1; end
			checks++;
			if (fq !== fm[fa]) bad("VRAM_FW after a clear", fq, fm[fa]);
		end
	end
	fw_done = 1;
end

// ---- the divider against LPM_REMAINDERPOSITIVE's definition: numer = quotient x denom + r, 0 <= r < |denom| ----
reg         ds = 0;
reg  [63:0] dn = 0;
reg  [31:0] dd = 1;
wire [63:0] dq;
p3do_math_div div (.clk(clk), .start(ds), .numer(dn), .denom(dd), .quotient(dq));
initial begin : div_test
	integer k;
	reg signed [97:0] r, ad;
	repeat (4) @(posedge clk);
	#1;
	for (k = 0; k < N/20; k++) begin
		dn = {$urandom, $urandom} >> ($urandom % 64);
		if ($urandom % 2) dn = ~({$urandom, $urandom} >> ($urandom % 64));
		ds = 1; @(posedge clk); #1; ds = 0;     // the edge that loads denom
		dd = ($urandom % 2) ? ($urandom >> ($urandom % 32)) | 32'd1 : ~($urandom >> (1 + $urandom % 31));
		repeat (11) @(posedge clk);
		@(negedge clk);                           // before edge 12
		r  = $signed(dn) - $signed(dq) * $signed(dd);
		ad = dd[31] ? -98'($signed(dd)) : 98'($signed(dd));
		checks++;
		if (dd != 32'd0 && dn != 64'h8000000000000000 && (r < 0 || r >= ad)) bad("divider", {dn, dd, dq}, 0);
		@(posedge clk); #1;
	end
	div_done = 1;
end

// ---- dpram_dif, 16 bits in, 8 bits out ----
reg  [9:0]  ta = 0; reg [15:0] td = 0; reg twe = 0; reg [10:0] tb = 0; wire [7:0] tq; wire [15:0] tqa;
dpram_dif #(10,16,11,8) toc (.clock(clk), .address_a(ta), .data_a(td), .wren_a(twe), .q_a(tqa), .address_b(tb), .data_b(8'd0), .wren_b(1'b0), .q_b(tq));
reg  [7:0]  tm [0:2047]; reg [7:0] tmq = 0; reg tok = 0;
integer j;
initial for (j = 0; j < 2048; j++) tm[j] = 0;
always @(posedge clk) begin
	if (tok && tq !== tmq) bad("dpram_dif", tq, tmq);
	tmq <= tm[tb]; tok <= !(twe && ta == tb[10:1]);
	if (twe) begin tm[{ta, 1'b0}] <= td[7:0]; tm[{ta, 1'b1}] <= td[15:8]; end
	ta <= 10'($urandom % 16); tb <= 11'($urandom % 32); td <= 16'($urandom); twe <= $urandom % 2 == 0;
end

// ---- p3do_dpram, the core's shapes: a read without a clock, the old word before the write's edge and the new one after ----
generate for (g = 0; g < 4; g++) begin : dp
	localparam W = g == 0 ? 16 : g == 1 ? 22 : 32, A = g == 0 ? 9 : g == 1 ? 7 : g == 2 ? 5 : 3, B = g < 2 ? 1 : 4;
	reg  [A-1:0] wa = 0, ra = 0; reg [W-1:0] d = 0; reg we = 0; reg [B-1:0] be = 0; wire [W-1:0] q;
	p3do_dpram #(.width(W), .widthad(A), .width_byteena(B)) dut (.inclock(clk), .data(d), .wraddress(wa), .wren(we), .byteena(be),
		.rdaddress(ra), .q(q), .outclock(1'b0), .aclr(1'b0), .inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0), .wraddressstall(1'b0), .rden(1'b1));
	reg  [W-1:0] m [0:2**A-1];
	integer i;
	initial for (i = 0; i < 2**A; i++) m[i] = 0;
	initial forever begin
		@(negedge clk);
		wa = $urandom; we = $urandom; be = $urandom; d = $urandom;
		ra = $urandom % 2 ? wa : $urandom;
		#1 if (q !== m[ra]) bad("p3do_dpram before the edge", q, m[ra]);
		@(posedge clk);
		for (i = 0; i < B; i++) if (we && be[i]) m[wa][i*(W/B) +: W/B] = d[i*(W/B) +: W/B];
		#1 if (q !== m[ra]) bad("p3do_dpram after the edge", q, m[ra]);
		checks += 2;
	end
end endgenerate

initial begin
	repeat (N) @(posedge clk);
	wait (fw_done && div_done);
	$display("%s p3do_ram: %0d checks, %0d errors, %0d look-ups held", errors == 0 && checks > N && held > N/200 ? "PASS" : "FAIL", checks, errors, held);
	$finish;
end

endmodule
