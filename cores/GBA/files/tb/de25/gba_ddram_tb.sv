// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/ddram.sv with de25/rtl/gba_fbw.sv: lines of the 2x picture on channel 5 while savestate words (channel 4) and
// cartridge reads (channel 1) run, on a port with random waits. Run by gba_ddram.sh.
`timescale 1ns/1ps
module tb;
reg clk=0; always #5 clk=~clk;
reg         busy=0;
wire  [7:0] bcnt, be; wire [28:0] addr; reg [63:0] rdata=0; reg rvalid=0; wire rd, we; wire [63:0] wdata;
reg  [27:1] a1=0, a4=0, a5=0; reg r1=0, r4=0, r5=0, w4=1; reg [63:0] d4, d5; wire [63:0] q1, q4; wire y1, y4, y5;

ddram u(.DDRAM_CLK(clk), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bcnt), .DDRAM_ADDR(addr), .DDRAM_DOUT(rdata), .DDRAM_DOUT_READY(rvalid),
	.DDRAM_RD(rd), .DDRAM_DIN(wdata), .DDRAM_BE(be), .DDRAM_WE(we),
	.ch1_addr(a1), .ch1_dout(q1), .ch1_din(16'd0), .ch1_req(r1), .ch1_rnw(1'b1), .ch1_ready(y1),
	.ch2_addr(27'd0), .ch2_dout(), .ch2_din(32'd0), .ch2_req(1'b0), .ch2_rnw(1'b1), .ch2_ready(),
	.ch3_addr(25'd0), .ch3_dout(), .ch3_din(16'd0), .ch3_req(1'b0), .ch3_rnw(1'b1), .ch3_ready(),
	.ch4_addr(a4), .ch4_dout(q4), .ch4_din(d4), .ch4_req(r4), .ch4_rnw(w4), .ch4_be(8'hFF), .ch4_ready(y4),
	.ch5_addr(a5), .ch5_din(d5), .ch5_req(r5), .ch5_ready(y5));

// memory: the frame at 0x3800_0000 (4 MB), the savestate at 0x3E00_0000, a pattern anywhere else
reg [63:0] frame[0:(1<<20)-1]; reg [63:0] st[0:1023];
function [63:0] pat(input [28:0] a); pat={a,3'd0,~a,3'd5}; endfunction
function [63:0] px(input [7:0] f, input [7:0] y, input [15:0] x); px={f,y,x,32'hC0DE0000^{16'd0,x}*32'd7}; endfunction
integer err=0, wleft=0, rleft=0, rwait=0, n, cmds=0, lat=0; reg [28:0] wa, ra;
integer rl0=0; reg pb=0; reg [28:0] pa; reg [7:0] pc; reg [63:0] pd; reg prd, pwe;
always @(posedge clk) begin
	// a command that waits must not change
	if(pb && (rd!==prd || we!==pwe || ((prd|pwe) && (addr!==pa || bcnt!==pc)) || (pwe && wdata!==pd))) err=err+1;
	rvalid<=0; rl0=rleft;
	if(rd & we) err=err+1;
	if(!busy) begin
		if(we) begin
			if(wleft==0) begin wa=addr; wleft=bcnt; cmds=cmds+1; end
			if(be!==8'hFF || addr[28:25]!==4'b0011) err=err+1;
			if(wa[24:20]==5'b10000) frame[wa[19:0]]=wdata;
			else if(wa[24:10]==15'b111000000000000) st[wa[9:0]]=wdata;
			else err=err+1;
			wa=wa+1; wleft=wleft-1;
		end
		if(rd) begin
			if(wleft!=0 || rleft!=0) err=err+1;
			ra=addr; rleft=bcnt; rwait=20+($random&31);
		end
	end
	else if(wleft!=0 && rd) err=err+1;
	if(rleft!=0) begin
		if(rwait!=0) rwait=rwait-1;
		else if($random&1) begin rvalid<=1; rdata<=(ra[24:10]==15'b111000000000000)?st[ra[9:0]]:pat(ra); ra=ra+1; rleft=rleft-1; end
	end
	pb=busy; pa=addr; pc=bcnt; pd=wdata; prd=rd; pwe=we;
	// busy means a full command queue, so never while a read's data is on its way (ddr_axi4 answers in order):
	// upstream's controller takes no data while busy
	busy <= #1 rl0==0 && rleft==0 && ($random&3)==0;
end

reg go=0, stop=0; integer x, y, f, t0, tline=0, tmax=0;
// the core's order: two lines at once, one word of each in turn, each word after the last one is taken
initial begin
	#200;
	for(f=0;f<2;f=f+1) for(y=0;y<160;y=y+1) begin
		if(y>6 && y<154) y=154;
		t0=$time;
		for(x=0;x<480;x=x+1) begin
			a5={4'b1000,f[1:0],2'b00,y[7:0],x[0],x[8:1],2'b00}; d5=px(f,y,x); r5=1;
			@(posedge clk); #1 r5=0; while(!y5) @(posedge clk) #1;
		end
		tline=($time-t0)/10; if(tline>tmax) tmax=tline;
		repeat(300) @(posedge clk); #1;
	end
	repeat(400) @(posedge clk);
	for(f=0;f<2;f=f+1) for(y=0;y<160;y=y+1) begin
		if(y>6 && y<154) y=154;
		for(x=0;x<480;x=x+1) if(frame[{f[0],2'b00,y[7:0],x[0],x[8:1]}]!==px(f,y,x)) err=err+1;
	end
	stop=1; repeat(400) @(posedge clk);
	$display("write commands %0d for 12480 words, longest line %0d clocks, errors %0d", cmds, tmax, err);
	if(err==0) $display("PASS"); else $display("FAIL");
	$finish;
end
initial begin
	#300; #1;
	for(n=0;!stop;n=n+1) begin
		a4={3'b111,12'd0,n[9:0],2'b00}; d4={n,~n}; w4=0; r4=1; @(posedge clk); #1 r4=0; while(!y4) @(posedge clk) #1;
		w4=1; r4=1; @(posedge clk); #1 r4=0; while(!y4) @(posedge clk) #1;
		if(q4!=={n,~n}) err=err+1;
		repeat($random&63) @(posedge clk); #1;
	end
end
integer m;
initial begin
	#305; #1;
	for(m=0;!stop;m=m+1) begin
		a1={6'd0,m[18:0],2'b00}; r1=1; @(posedge clk); #1 r1=0; while(!y1) @(posedge clk) #1;
		if(q1!==pat({4'b0011,a1[27:3]})) err=err+1;
		repeat(100+($random&255)) @(posedge clk); #1;   // channel 1 goes first: without a pause it would take the port
	end
end
initial #20000000 begin $display("FAIL: timeout, errors %0d", err); $finish; end
endmodule
