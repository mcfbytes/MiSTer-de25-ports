// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/gb_ram.sh: each module of de25/rtl/gb_ram_a5.sv in lockstep with a model of the altsyncram it replaces, as
// rtl/dpram.vhd sets it (BIDIR_DUAL_PORT, outputs unregistered, NEW_DATA on the own port, the other port's write in the
// same clock undefined; in dpram_dif the low byte of a 16-bit word at the even address).
`timescale 1ns/1ps
module alt #(parameter AW = 8, DW = 8) (input clka, input [AW-1:0] aa, input [DW-1:0] da, input wa, output reg [DW-1:0] qa,
	input clkb, input [AW-1:0] ab, input [DW-1:0] db, input wb, output reg [DW-1:0] qb);
reg [DW-1:0] m [0:2**AW-1]; integer i;
initial begin for (i = 0; i < 2**AW; i = i + 1) m[i] = 0; qa = 0; qb = 0; end
// #0: a gated clock's edge comes a delta after the other's
always @(posedge clka) begin #0; qa <= wa ? da : (clkb && wb && ab == aa) ? {DW{1'bx}} : m[aa]; if (wa) m[aa] <= da; end
always @(posedge clkb) begin #0; qb <= wb ? db : (clka && wa && ab == aa) ? {DW{1'bx}} : m[ab]; if (wb) m[ab] <= db; end
endmodule

module gb_ram_tb;
integer rs = 7, bad = 0, nc = 0, nx = 0, c, i, held = 0;
reg clk = 0; always #10 clk = ~clk;
integer mode = 0;
reg ce = 0; always @(negedge clk) ce <= mode == 0 ? ($random(rs) & 7) == 0 : mode == 1 ? $random(rs) : mode == 2;   // the gate changes on the falling edge
wire clk_cpu = clk & ce;
reg [6:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] m_qa, m_qb, d_qa, d_qb, n_qa, n_qb, e_qa, e_qb;
alt #(7, 8) m_gate(clk_cpu, aa, da, wa, m_qa, clk, ab, db, wb, m_qb);
gb_a5_dpram_ce #(7, 8) d_gate(.clock(clk), .ce_a(ce), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(d_qa), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(d_qb));
alt #(7, 8) m_one(clk, aa, da, wa, n_qa, clk, ab, db, wb, n_qb);
dpram #(7, 8) d_one(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(e_qa), .clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(e_qb));
task eq(input [8*10-1:0] what, input [23:0] want, input [23:0] got, input [23:0] mask);
	if (^(want & mask) === 1'bx) nx = nx + 1;
	else begin nc = nc + 1; if ((want & mask) !== (got & mask)) begin bad = bad + 1; if (bad < 10) $display("%0t %0s: %h, wanted %h", $time, what, got, want); end end
endtask
// compared at both levels of the clock: the hold must be right between the CPU's edges too
always @(clk) begin #4; eq("ce a", m_qa, d_qa, 24'hFF); eq("ce b", m_qb, d_qb, 24'hFF); eq("one a", n_qa, e_qa, 24'hFF); eq("one b", n_qb, e_qb, 24'hFF); if (!d_gate.ce_q) held = held + 1; end

// two clocks: tiles (write clk, read clk2) and the colour table (read clk2, write clk)
reg clk2 = 0; always #5 clk2 = ~clk2;
reg [7:0] ra = 0; wire [15:0] s_q, sm_q; reg [15:0] sd = 0; reg sw = 0; reg [7:0] swa = 0;
gb_a5_sdp #(8, 16) d_sdp(.wclk(clk), .wa(swa), .we(sw), .d(sd), .rclk(clk2), .ra(ra), .q(s_q));
alt #(8, 16) m_sdp(clk, swa, sd, sw, , clk2, ra, 16'd0, 1'b0, sm_q);
reg [14:0] la = 0, lwa = 0; reg lw = 0; reg [23:0] ld = 0; wire [23:0] l_q, lm_q;
gb_a5_color_lut d_lut(.clock_a(clk2), .address_a(la), .q_a(l_q), .clock_b(clk), .address_b(lwa), .data_b(ld), .wren_b(lw));
alt #(15, 24) m_lut(clk2, la, 24'd0, 1'b0, lm_q, clk, lwa, ld, lw, );
always @(clk2) begin #2; if (!(sw && swa == ra)) eq("sdp", sm_q, s_q, 24'hFFFF); if (!(lw && lwa == la)) eq("lut", lm_q, l_q, 24'hFFFFFF); end

// boot ROM: 16-bit downloads, 8-bit reads
reg [11:0] ba = 0; reg [10:0] bw = 0; reg we = 0; reg [15:0] bd = 0; wire [7:0] b_q; reg [7:0] bm [0:4095]; reg [7:0] bm_q; integer since = 9;
gb_a5_boot_rom d_boot(.clock(clk), .address_a(ba), .q_a(b_q), .address_b(bw), .wren_b(we), .data_b(bd));
always @(posedge clk) begin bm_q <= bm[ba]; if (we) begin bm[{bw, 1'b0}] <= bd[7:0]; bm[{bw, 1'b1}] <= bd[15:8]; since = 0; end else since = since + 1; end

initial begin
	$readmemh("lut.hex", d_lut.lut); $readmemh("lut.hex", m_lut.m); $readmemh("boot.hex", d_boot.rom); $readmemh("boot.hex", bm);
	for (c = 0; c < 60000; c = c + 1) begin
		if (c % 20000 == 0) mode = c / 20000;
		@(posedge clk); #1;
		aa = $random(rs); ab = ($random(rs) & 3) ? $random(rs) : aa; da = $random(rs); db = $random(rs); wa = $random(rs); wb = ($random(rs) & 3) == 0;
		if (wa && wb && aa == ab) wb = 0;       // two writes to one word: undefined on both
		swa = $random(rs); sd = $random(rs); sw = $random(rs); ra = $random(rs);
		lwa = $random(rs) & 255; ld = $random(rs); lw = $random(rs); la = $random(rs);
		if (c % 6 == 0) begin bw = $random(rs); bd = $random(rs); we = $random(rs); end else we = 0;
		ba = $random(rs);
		if (since > 1 && c > 2) begin @(negedge clk); eq("boot", bm_q, b_q, 24'hFF); end
	end
	@(posedge clk); #1; we = 0; repeat (4) @(posedge clk);
	for (i = 0; i < 4096; i = i + 1) begin #1 ba = i; @(posedge clk); #5; eq("boot rom", bm[i], b_q, 24'hFF); end
	$display("gb_ram: %0d compares, %0d undefined in the model, %0d with the output held, %0d wrong", nc, nx, held, bad);
	if (bad == 0 && held > 20000 && nx > 100) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
