// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv as the DE25-Nano builds it, on a strict model of the board's IS42VM16320G-6 (CL3, single words), under
// the WonderSwan core's own traffic. Run by ws_sdram.sh. Every console read is checked on the clk_sys edge the core
// samples it on (de25/NOTES.md, "SDRAM"): a late word fails even if it is right.
`timescale 1ps/1ps

module tb;
parameter PH = 4521;                           // de25/core_up: SDRAM_CLK's phase
reg clk=1; always #4521 clk=~clk;              // clk_ram, 9042 ps; clk_sys is every third rising edge
reg clk_ph=0; always @(clk) clk_ph <= #PH clk;
reg init=1;
wire [15:0] dq; wire [12:0] A; wire [1:0] BA;
wire ml, mh, ncs, nwe, nras, ncas, cke, sclk;
reg  [24:1] a1=0, a2=0, a3=0;
reg  [15:0] d1=0, d2=0, d3=0;
reg   [1:0] be=0;
reg  r1=0, r2=0, r3=0, w3=0, rnw2=1;
wire [15:0] q2, q3;
wire y1, y2;
reg  ref_t=0, ref_a=0, autoref=0;              // the refresh request: the console's, or the paused core's own
wire dor = autoref ? ref_a : ref_t;

sdram u
(
	.init(init), .clk(clk), .clk_ph(clk_ph), .doRefresh(dor), .SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQML(ml),
	.SDRAM_DQMH(mh), .SDRAM_BA(BA), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas),
	.SDRAM_CKE(cke), .SDRAM_CLK(sclk),
	.ch1_addr({2'b00,a1}), .ch1_dout(), .ch1_din(d1), .ch1_req(r1), .ch1_rnw(1'b0), .ch1_ready(y1),
	.ch2_addr({2'b00,a2}), .ch2_dout(q2), .ch2_din(d2), .ch2_req(r2), .ch2_rnw(rnw2), .ch2_ready(y2),
	.ch3_addr({2'b00,a3}), .ch3_dout(q3), .ch3_din(d3), .ch3_be(be), .ch3_req(r3|w3), .ch3_rnw(r3), .ch3_ready()
);
chip            c0(sclk,  ncs, nras, ncas, nwe, A, BA, dq);
chip #(.AB(4))  c1(sclk, ~ncs, nras, ncas, nwe, A, BA, dq);

localparam NW=64;
reg [24:1] ad[0:NW-1]; reg [15:0] sh[0:NW-1];
integer i, j, n, k, err=0, reads=0, play=0, emerg=0, cnt=0, since=0, ph=0;
reg     ev[0:15]; reg [15:0] ed[0:15];
reg     got1=0, got2=0, dr1=0, dr2=0;
reg [15:0] s;

always @(posedge clk) begin
	if(y1) got1=1;
	if(y2) got2=1;
	// the controller's own refresh, for when nobody asks for one, must never start in play (state 10: STATE_RFSH)
	dr1 <= dor; dr2 <= dr1;
	if(play && u.state==10 && !dr2) emerg=emerg+1;
	// clk_sys is the clk_ram edge that finds ph at 2; swanTop.vhd's refreshCnt while the console is held
	ph <= (ph==2) ? 0 : ph+1;
	if(ph==2) begin
		ref_a <= autoref && cnt==127;
		if(autoref) cnt <= (cnt==127) ? 0 : cnt+1;
	end
end

// one clk_sys: the console's registers sample at the third edge, and drive their outputs after it
task sys; begin
	@(posedge clk); while(ph!=2) @(posedge clk);
	s = q3;
	if(ev[1]) begin reads=reads+1; if(s!==ed[1]) err=err+1; end
	for(i=1;i<15;i=i+1) begin ev[i]=ev[i+1]; ed[i]=ed[i+1]; end
	ev[15]=0;
	#1;
end endtask

task rd(input integer l); begin                // a console read, sampled l clk_sys later
	k=$random&(NW-1); a3=ad[k]; be=$random; r3=1; ev[l]=1; ed[l]=sh[k];
end endtask
task wr; begin
	k=$random&(NW-1); a3=ad[k]; be=$random; d3=$random; w3=1;
	if(be[0]) sh[k][7:0]=d3[7:0];
	if(be[1]) sh[k][15:8]=d3[15:8];
end endtask
task idle; begin r3=0; w3=0; end endtask

// normal speed: a chance to access and a refresh request on every ce_4x, 3 clk_sys apart; read data after 6
task normal(input integer m); begin
	autoref=0;
	for(n=0;n<m;n=n+1) begin
		ref_t=1; j=$random&7;
		if(j<3) rd(6); else if(j<5) wr;
		sys; idle; ref_t=0; sys; sys;
	end
	since=0;
end endtask

// fast forward: an access every 4 clk_sys or more, read data after 4; a refresh only when 127 clk_sys have passed
task fast(input integer m); begin
	autoref=0;
	for(n=0;n<m;n=n+1) begin
		if(since>=127) begin
			ref_t=1; j=$random&3;
			if(j==0) wr; else if(j==1) rd(4);
			sys; idle;
			if(j<2) begin sys; sys; sys; end
			ref_t=0; since=0;
			repeat(5) sys;
			since=6;
		end
		else begin
			j=$random&7;
			if(j<4) rd(4); else if(j<6) wr;
			sys; idle; sys; sys; sys; since=since+4;
			j=$random&3; repeat(j) sys; since=since+j;
		end
	end
end endtask

// a pause that starts with the access that swallows its first refresh request, then fast forward again
task ffpause; begin
	autoref=0;
	while(since<127) begin sys; since=since+1; end
	rd(4); sys; idle; ref_t=1; sys; ref_t=0; since=0;
	j=$random&127; if(j>110) j=110;
	repeat(j+5) sys; since=j+5;
	fast(60);
end endtask

// savestates: groups of four words, 4 clk_sys a read and 3 a write, kept away from the refresh (SSMEM_busy)
task state(input integer m); begin
	if(!autoref) cnt=since;
	autoref=1;
	for(n=0;n<m;n=n+1) begin
		while(cnt>105 || cnt<2) sys;
		sys;                                   // savestates.vhd sees SSMEM_busy low, then registers the request
		if($random&1) repeat(4) begin rd(4); sys; idle; sys; sys; sys; end
		else          repeat(4) begin wr;    sys; idle; sys; sys; end
		j=$random&31; repeat(j+3) sys;
	end
	while(cnt>100 || cnt<8) sys;
	since=cnt;
end endtask

// a download, one word at a time, as hps_io and ioctl_wait pace it
task load(input integer m); begin
	if(!autoref) cnt=since;
	autoref=1;
	for(n=0;n<m;n=n+1) begin
		k=(n<NW) ? n : ($random&(NW-1)); a1=ad[k]; d1=$random; sh[k]=d1; got1=0; r1=1;
		sys; r1=0; while(!got1) sys;
		j=$random&3; repeat(j+2) sys;
	end
end endtask

// a save transfer on clk_ram, back to back
task save(input integer m); begin
	if(!autoref) cnt=since;
	autoref=1;
	for(n=0;n<m;n=n+1) begin
		k=$random&(NW-1); a2=ad[k]; rnw2=$random; d2=$random; got2=0; r2=1;
		if(!rnw2) sh[k]=d2;
		@(posedge clk); #1; r2=0;
		while(!got2) begin @(posedge clk); #1; end
		if(rnw2) begin reads=reads+1; if(q2!==sh[k]) err=err+1; end
		@(posedge clk); #1;
	end
	repeat(200) sys;
	while(cnt>100 || cnt<8) sys;
	since=cnt;
end endtask

initial begin
	for(i=0;i<16;i=i+1) begin ev[i]=0; ed[i]=0; end
	// any word of the 32 MB, then runs in one row and rows of one bank
	for(i=0;i<NW;i=i+1) ad[i]=$random;
	for(i=8;i<24;i=i+1) ad[i]={ad[8][24:10],9'(i*3)};
	for(i=24;i<32;i=i+1) ad[i]={ad[8][24:23],13'(i*77),9'(i)};
	for(i=0;i<NW;i=i+1) for(j=0;j<i;j=j+1) if(ad[i]==ad[j]) ad[i]=ad[i]^24'h5A5A5+i;
	repeat(20) @(posedge clk); #1 init=0;
	repeat(24000) @(posedge clk);
	sys;
	load(400);
	repeat(200) sys; while(cnt>100 || cnt<8) sys;
	play=1; normal(20000); fast(20000);
	repeat(200) ffpause;
	normal(2000);
	play=0; save(4000);
	play=1; state(3000); fast(4000); normal(4000);
	play=0; save(4000); load(1000); repeat(20) sys;
	$display("reads checked %0d, wrong or late %0d, refreshes of its own in play %0d", reads, err, emerg);
	c0.rep("chip 0"); c1.rep("chip 1");
	if(err==0 && emerg==0 && reads>20000 && c0.viol(0)==0 && c1.viol(0)==0 && c0.n_wr>5000 && c1.n_act==0 &&
	   c0.maxref<7.8125e6) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
