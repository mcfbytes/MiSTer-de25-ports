// SPDX-License-Identifier: GPL-3.0-or-later
// The Agilex 5 RAM forms (de25/rtl/cache_ram_a5.sv, cart_ram_tdp_a5.sv, rtl/arm_mapper_tables.sv, rtl/cdf_fastjump_table.sv under MISTER_DE25)
// in lockstep with the DE10's (renamed ref_*), compared where a clk_sys or clk_arm register would take each output.
`timescale 1ps/1ps
module tb;
	reg clk_arm=0, clk_sys=0; integer n=0;
	// 10 half periods of clk_arm to 2 of clk_sys, rising together
	always begin #7000; n=(n==9)?0:n+1; if (n==0) begin clk_arm<=1; clk_sys<=1; end else begin clk_arm<=~clk_arm; if (n==5) clk_sys<=0; end end

	reg [31:0] s=1; function [31:0] nx(input [31:0] v); nx = v*1103515245 + 12345; endfunction
	integer bad[0:5]; integer cmp=0, i, run=0; initial for (i=0;i<6;i=i+1) bad[i]=0;

	reg me=0, mw=0; reg [16:0] ma=0; reg [7:0] md=0;
	reg ae=0, aw=0; reg [14:0] aa=0; reg [31:0] ad=0; reg [3:0] as=0;
	wire [7:0] q0,q1; wire [31:0] r0,r1,w0,w1; wire ac0,ac1;
	cart_ram_tdp     u0(.clk_sys(clk_sys),.mapper_en(me),.mapper_write(mw),.mapper_addr(ma),.mapper_wdata(md),.mapper_rdata(q0),
		.clk_arm(clk_arm),.arm_en(ae),.arm_write(aw),.arm_addr(aa),.arm_wdata(ad),.arm_wstrb(as),.arm_rdata(r0),.arm_accepted(ac0),.mapper_word_rdata(w0));
	ref_cart_ram_tdp u1(.clk_sys(clk_sys),.mapper_en(me),.mapper_write(mw),.mapper_addr(ma),.mapper_wdata(md),.mapper_rdata(q1),
		.clk_arm(clk_arm),.arm_en(ae),.arm_write(aw),.arm_addr(aa),.arm_wdata(ad),.arm_wstrb(as),.arm_rdata(r1),.arm_accepted(ac1),.mapper_word_rdata(w1));

	reg [1:0] fam=1; reg [2:0] rev=0; reg [5:0] pl=0, il=0; reg pw=0, iw=0, pmw=0; reg [5:0] pi=0; reg [31:0] pd=0; reg [14:0] ta=0;
	wire [31:0] p0,p1,i0,i1;
	arm_mapper_tables     t0(.clk_sys(clk_sys),.family(fam),.revision(rev),.pointer_lookup_index(pl),.increment_lookup_index(il),
		.pointer(p0),.increment(i0),.sys_pointer_write(pw),.sys_pointer_index(pi),.sys_pointer_wdata(pd),
		.sys_increment_write(iw),.sys_increment_index(pi),.sys_increment_wdata(pd),.sys_map_write(pmw),.sys_map_index(pi),.sys_map_wdata(pd),
		.clk_arm(clk_arm),.arm_write(aw && ae),.arm_accepted(ac0),.arm_addr(ta),.arm_wdata(ad),.arm_wstrb(as));
	ref_arm_mapper_tables t1(.clk_sys(clk_sys),.family(fam),.revision(rev),.pointer_lookup_index(pl),.increment_lookup_index(il),
		.pointer(p1),.increment(i1),.sys_pointer_write(pw),.sys_pointer_index(pi),.sys_pointer_wdata(pd),
		.sys_increment_write(iw),.sys_increment_index(pi),.sys_increment_wdata(pd),.sys_map_write(pmw),.sys_map_index(pi),.sys_map_wdata(pd),
		.clk_arm(clk_arm),.arm_write(aw && ae),.arm_accepted(ac1),.arm_addr(ta),.arm_wdata(ad),.arm_wstrb(as));

	// the one-clock wrappers: spram through rtl/bram.v's cache_ram, and the two-port one
	reg [5:0] ca=0, cb=0; reg cwa=0, cwb=0; reg [31:0] cd=0; wire [31:0] c0,c1,da0,da1,db0,db1;
	cache_ram        #(.ADDR_WIDTH(6)) c_0(.clk_i(clk_sys),.addr_i(ca),.wren_i(cwa),.wdata_i(cd),.q_o(c0));
	ref_cache_ram    #(.ADDR_WIDTH(6)) c_1(.clk_i(clk_sys),.addr_i(ca),.wren_i(cwa),.wdata_i(cd),.q_o(c1));
	cache_ram_dp     #(.ADDR_WIDTH(6)) d_0(.clk_i(clk_sys),.addr_a_i(ca),.wren_a_i(cwa),.wdata_a_i(cd),.q_a_o(da0),.addr_b_i(cb),.wren_b_i(cwb),.wdata_b_i(~cd),.q_b_o(db0));
	ref_cache_ram_dp #(.ADDR_WIDTH(6)) d_1(.clk_i(clk_sys),.addr_a_i(ca),.wren_a_i(cwa),.wdata_a_i(cd),.q_a_o(da1),.addr_b_i(cb),.wren_b_i(cwb),.wdata_b_i(~cd),.q_b_o(db1));

	// the CDF jump table: images of odd lengths loaded, then every entry the image covers is read back
	reg js=0, jv=0; reg [24:0] ja=0; reg [7:0] jd=0; reg [14:0] jq=0; wire j0, j1; integer jbad=0, jcmp=0, jset=0, k, m, len; reg [31:0] js_r=5; reg jdone=0;
	cdf_fastjump_table     j_0(.clk_sys(clk_sys),.load_start(js),.load_addr(ja),.load_valid(jv),.load_data(jd),.query_addr(jq),.query_valid(j0));
	ref_cdf_fastjump_table j_1(.clk_sys(clk_sys),.load_start(js),.load_addr(ja),.load_valid(jv),.load_data(jd),.query_addr(jq),.query_valid(j1));
	initial begin
		for (m=0; m<6; m=m+1) begin
			case (m) 0: len=32768; 1: len=4099; 2: len=40000; 3: len=777; 4: len=2048; default: len=32768; endcase
			for (k=0; k<len; k=k+1) begin @(posedge clk_sys); #1000; js_r=nx(js_r);
				js=(k==0); jv=1; ja=k; jd=(js_r[18:16]<5) ? (js_r[21:20]==0 ? 8'h4C : {7'd0,&js_r[23:22]}) : js_r[31:24];
				if (js_r[19:16]==9) begin @(posedge clk_sys); #1000; js=0; jv=0; jq=js_r[30:16]; end end
			@(posedge clk_sys); #1000; jv=0; js=0;
			for (k=0; k<(len>32768 ? 32768 : len-2); k=k+1) begin jq=k; @(posedge clk_sys); #1000; jcmp=jcmp+1; jset=jset+j1; if (j0!==j1) jbad=jbad+1; end
			for (k=0; k<2000; k=k+1) begin js_r=nx(js_r); jq=js_r[30:16]%(len>32768 ? 32768 : len-2); @(posedge clk_sys); #1000; jcmp=jcmp+1; if (j0!==j1) jbad=jbad+1; end
		end
		jdone=1;
	end

	// inputs move 1 ns after their clock's edge
	always @(posedge clk_sys) begin #1000;
		s=nx(s); me=s[16]|s[17]; mw=s[18]; ma={8'd0,s[27:19]}; s=nx(s); md=s[23:16];
		pw=s[24]&s[25]; iw=s[26]&s[27]; pmw=s[28]&s[29]&~iw; s=nx(s); pi=s[21:16]%18; pl=s[27:22]%35; s=nx(s); il=s[21:16]; pd={s[15:0],s[31:16]};
		s=nx(s); ca={3'd0,s[18:16]}; cb={3'd0,s[21:19]}; cwa=s[22]; cwb=s[23]&(ca!=cb); s=nx(s); cd=s;
		if (n==0 && s[31:24]==0) begin fam=s[17:16]; rev=s[20:18]; end
	end
	reg [31:0] v=77;
	always @(posedge clk_arm) begin #1000;
		v=nx(v); ae=v[16]|v[17]; aw=v[18]; aa={8'd0,v[25:19]}; v=nx(v); ad={v[15:0],v[31:16]}; v=nx(v); as=v[19:16];
		case (v[21:20]) 0: ta=15'h1B0+v[26:22]; 1: ta=15'h1C0+v[27:22]; 2: ta=15'h2B0+v[27:22]; 3: ta=15'h020+v[27:22]; endcase
	end
	always @(posedge clk_sys) if (run) begin cmp=cmp+1;
		if (q0!==q1 || w0!==w1) bad[0]=bad[0]+1; if (p0!==p1) bad[2]=bad[2]+1; if (i0!==i1) bad[3]=bad[3]+1;
		if (c0!==c1) bad[4]=bad[4]+1; if (da0!==da1 || db0!==db1) bad[5]=bad[5]+1; end
	always @(posedge clk_arm) if (run) if (r0!==r1 || ac0!==ac1) bad[1]=bad[1]+1;
	initial begin
		repeat(8) @(posedge clk_sys); run=1; repeat(30000) @(posedge clk_sys); wait(jdone);
		$display("jump table: %0d reads, %0d entries set, %0d differ", jcmp, jset, jbad);
		$display("compares %0d: cart RAM mapper side %0d, ARM side %0d, pointer table %0d, increment table %0d, one port %0d, two ports %0d differ",
			cmp,bad[0],bad[1],bad[2],bad[3],bad[4],bad[5]);
		if (jbad!=0 || jset<100 || bad[0]|bad[1]|bad[2]|bad[3]|bad[4]|bad[5]) $display("BAD"); else $display("OK"); $finish;
	end
endmodule
