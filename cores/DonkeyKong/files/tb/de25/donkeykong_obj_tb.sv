// SPDX-License-Identifier: GPL-3.0-or-later
// dkong_obj with clock enables (MISTER_DE25) beside upstream's text with its five made clocks, on the core's own H/V counter,
// random object RAM bytes and ROMs. The reference has its same-edge data late, which is how a made clock sees it in logic.
`timescale 1ns/1ps
module donkeykong_obj_tb;
reg clk = 0; always #20 clk = ~clk;
wire ce12, c12; wire [9:0] hc; wire [7:0] vc, vf; wire cbl;
dkong_hv_count hv(.I_CLK(clk), .RST_n(rst_n), .V_FLIP(vflip), .H_OFFSET(9'd0), .V_OFFSET(9'd0),
	.O_CLK(c12), .O_CLK_EN(ce12), .H_CNT(hc), .V_CNT(vc), .VF_CNT(vf), .H_BLANKn(), .V_BLANKn(), .C_BLANKn(cbl), .H_SYNCn(), .V_SYNCn());
reg rst_n = 0, vflip = 0, flipn = 1, flip = 0, pest = 0, dlw = 0; reg [15:0] dla = 0; reg [7:0] dld = 0, od = 0;
wire [5:0] q_ref, q_de; wire bl_ref, bl_de, fv_ref, fv_de, fh_ref, fh_de;
`define PORTS(q, bl, fv, fh) .CLK_24M(clk), .CLK_12M(c12), .CLK_12M_EN(ce12), .I_PESTPLCE(pest), .I_AB(10'd0), .I_OBJ_D(od), \
	.I_OBJ_WRn(1'b1), .I_OBJ_RDn(1'b1), .I_OBJ_RQn(1'b1), .I_2PSL(1'b0), .I_FLIPn(flipn), .I_CMPBLKn(cbl), .I_H_CNT(hc), \
	.I_VF_CNT(vf), .O_DB(), .O_OBJ_DO(q), .O_FLIP_VRAM(fv), .O_FLIP_HV(fh), .O_L_CMPBLKn(bl), \
	.DL_ADDR(dla), .DL_WR(dlw), .DL_DATA(dld), .flip_screen(flip)
dkong_obj_ref r(`PORTS(q_ref, bl_ref, fv_ref, fh_ref));
dkong_obj     d(`PORTS(q_de,  bl_de,  fv_de,  fh_de));
int unsigned n = 0, differ = 0, lit = 0, n5 = 0, n8 = 0, n3 = 0, n8n = 0, FRAMES = 12;
reg [5:0] l5 = 0; reg [7:0] l8 = 0, l3 = 0;
// compared just before every edge of either polarity
always @(clk) begin #19;
	if (rst_n) begin
		n++;
		if ({q_ref, bl_ref, fv_ref, fh_ref, r.W_8H_Q, r.W_6J_Q, r.W_5L_Q, r.W_4L_Q, r.W_3E_Q, r.W_8N_Q} !==
		    {q_de,  bl_de,  fv_de,  fh_de,  d.W_8H_Q, d.W_6J_Q, d.W_5L_Q, d.W_4L_Q, d.W_3E_Q, d.W_8N_Q}) begin
			if (differ < 8) $display("     differ at %0t: H %0d q %h/%h 8H %h/%h 6J %h/%h 5L %h/%h 4L %b/%b 3E %h/%h 8N %b/%b", $time, hc,
				q_ref, q_de, r.W_8H_Q, d.W_8H_Q, r.W_6J_Q, d.W_6J_Q, r.W_5L_Q, d.W_5L_Q, r.W_4L_Q, d.W_4L_Q, r.W_3E_Q, d.W_3E_Q, r.W_8N_Q, d.W_8N_Q);
			differ++;
		end
		if (q_de != 0) lit++;
		if (d.W_5L_Q != l5) n5++; if (d.W_8H_Q != l8) n8++; if (d.W_3E_Q != l3) n3++; if (d.W_8N_Q) n8n++;
		l5 <= d.W_5L_Q; l8 <= d.W_8H_Q; l3 <= d.W_3E_Q;
	end
end
always @(posedge clk) if (c12) od <= $urandom;
initial begin
	void'($value$plusargs("frames=%d", FRAMES));
	for (int a = 'hA000; a < 'hE000; a++) begin @(negedge clk); dla = 16'(a); dld = $urandom; dlw = 1; end
	@(negedge clk) dlw = 0;
	repeat (4000) @(posedge clk); @(negedge clk) rst_n = 1;
	for (int f = 0; f < FRAMES; f++) begin
		{pest, flip, flipn, vflip} = 4'(f ^ (f >> 2));
		repeat (1536 * 264) @(posedge clk);
	end
	$display("%s donkeykong_obj: %0d half clocks, %0d differ; line buffer steps %0d, latched rows %0d, column steps %0d, U_8N high %0d, dots lit %0d",
		differ == 0 && n5 > 1000 && n8 > 1000 && n3 > 1000 && n8n > 100 && lit > 1000 ? "PASS" : "FAIL", n, differ, n5, n8, n3, n8n, lit);
	$finish;
end
endmodule
