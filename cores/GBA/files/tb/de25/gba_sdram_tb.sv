// SPDX-License-Identifier: GPL-3.0-or-later
// Strict model of one IS42VM16320G-6 (CL2, burst reads of 4, single writes) and a random load on rtl/sdram.sv.
// Run by gba_sdram.sh. It checks every command time of the data sheet, the start-up and the data of all three channels.
`timescale 1ps/1ps

module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule

module chip #(parameter tRCD=18000, tRP=18000, tRC=60000, tRAS=42000, tRRD=12000, tWR=15000, tRFC=80000, T=9934)
(input clk, input cs, ras, cas, we, input [12:0] a, input [1:0] ba, inout [15:0] dq);

integer v_rcd=0, v_rp=0, v_rc=0, v_ras=0, v_rrd=0, v_rfc=0, v_refopen=0, v_closed=0, v_ap=0, v_init=0, v_mrd=0;
integer n_act=0, n_rd=0, n_wr=0, n_ref=0, n_mode=0, n_pre=0, i;
real    act[0:3], cls[0:3], ref_t=-1e9, mode_t=-1e9, pre_t=-1e9, lastact=-1e9, t, maxref=0;
reg     open[0:3], ap[0:3];
reg [12:0] row[0:3];
reg [15:0] mem[0:(1<<25)-1];
reg [15:0] pd[0:7], q;
reg        pv[0:7], qv=0;
reg  [9:0] c;

initial for(i=0;i<8;i=i+1) begin
	pv[i]=0;
	if(i<4) begin act[i]=-1e9; cls[i]=-1e9; open[i]=0; ap[i]=0; end
end

// the word is on the pins from 8 ns after its clock edge (CL2 access time) to 8 ns after the next one
assign dq = qv ? q : 16'bz;

function integer viol(input dummy);
	viol = v_rcd+v_rp+v_rc+v_ras+v_rrd+v_rfc+v_refopen+v_closed+v_ap+v_init+v_mrd;
endfunction

always @(posedge clk) begin
	t = $realtime;
	qv <= #8000 pv[0]; q <= #8000 pd[0];
	for(i=0;i<7;i=i+1) begin pd[i]=pd[i+1]; pv[i]=pv[i+1]; end
	pv[7]=0;
	for(i=0;i<4;i=i+1) if(ap[i] && t>=cls[i]-tRP) open[i]=0;

	if(!cs && {ras,cas,we}!=3'b111) begin
		if(t-mode_t < 2*T-1) v_mrd=v_mrd+1;
		if(t-ref_t < tRFC) v_rfc=v_rfc+1;
		case({ras,cas,we})
			3'b000: begin
				n_mode=n_mode+1; mode_t=t;
				if(a!==13'b0001000100010 || ba!==0) v_init=v_init+1;   // CL2, burst 4, single writes
				if(n_ref<2 || !n_pre) v_init=v_init+1;
				for(i=0;i<4;i=i+1) if(open[i] || t<cls[i]) v_init=v_init+1;
			end
			3'b010: begin
				n_pre=n_pre+1;
				if(!a[10]) v_init=v_init+1;                            // the controller only ever closes all banks
				if(n_mode==0 && t<100e6) v_init=v_init+1;              // 100 us of clock before the first command
				for(i=0;i<4;i=i+1) begin open[i]=0; ap[i]=0; cls[i]=t+tRP; end
			end
			3'b001: begin
				n_ref=n_ref+1;
				for(i=0;i<4;i=i+1) if(t<cls[i] || (open[i] && !ap[i])) v_refopen=v_refopen+1;
				if(n_mode && n_ref>3 && t-ref_t>maxref) maxref=t-ref_t;
				ref_t=t;
			end
			3'b011: begin
				n_act=n_act+1;
				if(!n_mode) v_init=v_init+1;
				if(t<cls[ba] || (open[ba] && !ap[ba])) v_rp=v_rp+1;
				if(t-act[ba]<tRC) v_rc=v_rc+1;
				if(t-lastact<tRRD) v_rrd=v_rrd+1;
				act[ba]=t; lastact=t; open[ba]=1; ap[ba]=0; row[ba]=a;
			end
			3'b101: begin
				n_rd=n_rd+1;
				if(t-act[ba]<tRCD) v_rcd=v_rcd+1;
				if(!open[ba]) v_closed=v_closed+1;
				if(ap[ba]) v_ap=v_ap+1;
				for(i=0;i<4;i=i+1) begin c={a[9:2],2'(a[1:0]+i)}; pd[i]=mem[{ba,row[ba],c}]; pv[i]=1; end
				if(a[10]) begin ap[ba]=1; cls[ba]=t+4*T+tRP; if(cls[ba]-tRP-act[ba]<tRAS) v_ras=v_ras+1; end
			end
			3'b100: begin
				n_wr=n_wr+1;
				if(t-act[ba]<tRCD) v_rcd=v_rcd+1;
				if(!open[ba]) v_closed=v_closed+1;
				if(ap[ba]) v_ap=v_ap+1;
				if(^dq===1'bx) v_closed=v_closed+1;
				if(!a[11]) mem[{ba,row[ba],a[9:0]}][ 7:0]=dq[ 7:0];
				if(!a[12]) mem[{ba,row[ba],a[9:0]}][15:8]=dq[15:8];
				if(a[10]) begin ap[ba]=1; cls[ba]=t+tWR+tRP; if(cls[ba]-tRP-act[ba]<tRAS) v_ras=v_ras+1; end
			end
			default: v_init=v_init+1;
		endcase
	end
end

task rep(input [63:0] n);
	$display("  %s ACT %0d RD %0d WR %0d REF %0d, longest refresh gap %0.1f us | violations: tRCD %0d tRP %0d tRC %0d tRAS %0d tRRD %0d tRFC %0d REF-not-precharged %0d closed-bank %0d auto-precharge-pending %0d start-up %0d tMRD %0d",
		n, n_act, n_rd, n_wr, n_ref, maxref/1e6, v_rcd, v_rp, v_rc, v_ras, v_rrd, v_rfc, v_refopen, v_closed, v_ap, v_init, v_mrd);
endtask
endmodule

module tb;
reg clk=0; always #4967 clk=~clk;
reg init=1;
wire clk_ph = ~clk;                       // de25/core_mhz: 180 degrees
wire [15:0] dq; wire [12:0] A; wire [1:0] BA;
wire ml, mh, ncs, nwe, nras, ncas, cke, sclk;
reg  [26:1] a1=0, a2=0; reg [24:1] a3=0;
reg  r1=0, r2=0, r3=0, w2=1, w3=1;
reg  [31:0] d2; reg [15:0] d3;
wire [63:0] q1; wire [31:0] q2; wire [15:0] q3;
wire y1, y2, y3;

sdram u
(
	.init(init), .clk(clk), .clk_ph(clk_ph), .SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(BA),
	.SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .SDRAM_CLK(sclk),
	.ch1_addr(a1), .ch1_dout(q1), .ch1_din(16'd0), .ch1_req(r1), .ch1_rnw(1'b1), .ch1_ready(y1),
	.ch2_addr(a2), .ch2_dout(q2), .ch2_din(d2), .ch2_req(r2), .ch2_rnw(w2), .ch2_ready(y2),
	.ch3_addr(a3), .ch3_dout(q3), .ch3_din(d3), .ch3_req(r3), .ch3_rnw(w3), .ch3_ready(y3)
);
chip c0(sclk,  ncs, nras, ncas, nwe, A, BA, dq);
chip c1(sclk, ~ncs, nras, ncas, nwe, A, BA, dq);

// 64 lines of 8 bytes anywhere in the 128 MB (channels 1 and 2) and 64 save words above them (channel 3)
reg [26:3] line[0:63]; reg [31:0] sh[0:127];
reg [24:1] sline[0:63]; reg [15:0] ssh[0:63];
integer n, g, lat, err=0, op, mode, m1=0, m2r=0, m2w=0, n1=0, n2r=0, n2w=0;
real s1=0, s2r=0, s2w=0;
reg [6:0] ix;

task bus(input which, input wr, output integer l); begin        // which: 0 channel 2, 1 channel 1
	l=0;
	if(which) r1=1; else begin w2=~wr; r2=1; end
	@(posedge clk); #1 r1=0; r2=0;
	while(which ? !y1 : !y2) begin @(posedge clk); #1 l=l+1; end
	l=l+1;
end endtask
task save(input wr); begin
	w3=~wr; r3=1; @(posedge clk); #1 r3=0; while(!y3) begin @(posedge clk); #1; end
end endtask

initial begin
	mode = $test$plusargs("back") ? 1 : 0;
	for(n=0;n<64;n=n+1) begin line[n]=$random; sline[n]=$random; end
	// both sides of the 64 MB line, where the second chip starts, and the ends of the memory
	line[0]=24'h7FFFFF; line[1]=24'h800000; line[2]=24'h000000; line[3]=24'hFFFFFF;
	repeat(20) @(posedge clk); init=0; #1;
	for(n=0;n<128;n=n+1) begin a2={line[n[6:1]],n[0],1'b0}; d2=$random; sh[n]=d2; bus(0,1,lat); end
	for(n=0;n<60000;n=n+1) begin
		op=$random&15; g=mode?0:($random&7); repeat(g) @(posedge clk); #1;
		ix=$random; a2={line[ix[6:1]],ix[0],1'b0}; a1=a2;
		if(op<6) begin
			bus(1,0,lat); s1=s1+lat; n1=n1+1; if(lat>m1) m1=lat;
			@(posedge clk); #1;                                    // the last word comes a clock after ready
			if(q1!=={sh[ix^7'd1],sh[ix]}) err=err+1;
		end
		else if(op<11) begin
			bus(0,0,lat); s2r=s2r+lat; n2r=n2r+1; if(lat>m2r) m2r=lat;
			if(q2!==sh[ix]) err=err+1;
		end
		else if(op<15) begin d2=$random; sh[ix]=d2; bus(0,1,lat); s2w=s2w+lat; n2w=n2w+1; if(lat>m2w) m2w=lat; end
		else begin
			a3=sline[ix[5:0]]; d3=$random; ssh[ix[5:0]]=d3;
			// a save word is 8 bytes of memory: keep the shadow of any line it covers
			save(1); for(op=0;op<64;op=op+1) if({line[op]}=={a3,1'b0}>>1) err=err+1000;
			save(0); if(q3!==d3) err=err+1;
		end
	end
	$display("mode %0d: clocks from request to ready: ch1 read %0.2f max %0d, ch2 read %0.2f max %0d, ch2 write %0.2f max %0d; wrong reads %0d",
		mode, s1/n1, m1, s2r/n2r, m2r, s2w/n2w, m2w, err);
	c0.rep("chip 0"); c1.rep("chip 1");
	if(err==0 && c0.viol(0)==0 && c1.viol(0)==0 && c0.n_wr>100 && c1.n_wr>100 && c0.maxref<16e6 && c1.maxref<16e6) $display("PASS");
	else $display("FAIL");
	$finish;
end
endmodule
