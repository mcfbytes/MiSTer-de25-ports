// SPDX-License-Identifier: GPL-3.0-or-later
// A strict model of the board's IS42VM16320G-6 (CL3, single words) and the clock pin, for ws_sdram.sh and ws_core.sh.
// It counts every broken timing rule by name; the limits are the -6 part's, in ps.
`timescale 1ps/1ps

module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule

module chip #(parameter AB=24, tRCD=18000, tRP=18000, tRC=60000, tRAS=42000, tRRD=12000, tWR=15000, tRFC=80000,
	tAC=6000, tOH=2500, TRIP=4000, T=9042)
(input clk, input cs, ras, cas, we, input [12:0] a, input [1:0] ba, inout [15:0] dq);

integer v_rcd=0, v_rp=0, v_rc=0, v_ras=0, v_rrd=0, v_wr=0, v_rfc=0, v_open=0, v_closed=0, v_ap=0, v_init=0, v_mrd=0;
integer n_act=0, n_rd=0, n_wr=0, n_ref=0, n_mode=0, n_pre=0, i;
real    act[0:3], pre[0:3], wr[0:3], ref_t=-1e9, mode_t=-1e9, lastact=-1e9, t, maxref=0;
reg     open[0:3];
reg [12:0] row[0:3];
reg [15:0] mem[0:(1<<AB)-1];
reg [23:0] ix;
reg [15:0] p0, p1, q=0;
reg        v0=0, v1=0, qv=0;

initial for(i=0;i<4;i=i+1) begin act[i]=-1e9; pre[i]=-1e9; wr[i]=-1e9; open[i]=0; end

// TRIP: the clock's way out to the chip and the data's way back, which the controller's capture clock counts on
assign dq = qv ? q : 16'bz;

function integer viol(input dummy);
	viol = v_rcd+v_rp+v_rc+v_ras+v_rrd+v_wr+v_rfc+v_open+v_closed+v_ap+v_init+v_mrd;
endfunction

always @(posedge clk) begin
	t = $realtime;
	// CL3: the word leaves on the second edge after READ and is good at the third
	if(v1) begin qv <= #(tAC+TRIP) 1'b1; q <= #(tAC+TRIP) p1; qv <= #(T+tOH+TRIP) 1'b0; end
	v1 = v0 & ~a[11] & ~a[12]; p1 = p0; v0 = 0;             // the byte masks act two clocks ahead

	if(!cs && {ras,cas,we}!=3'b111) begin
		if(t-mode_t < 2*T-1) v_mrd=v_mrd+1;
		if(t-ref_t < tRFC) v_rfc=v_rfc+1;
		case({ras,cas,we})
			3'b000: begin
				n_mode=n_mode+1; mode_t=t;
				if(a!==13'h230 || ba!==0) v_init=v_init+1;             // CL3, burst 1, single writes
				if(n_ref<8 || !n_pre) v_init=v_init+1;
				for(i=0;i<4;i=i+1) if(open[i] || t-pre[i]<tRP) v_init=v_init+1;
			end
			3'b010: begin
				n_pre=n_pre+1;
				if(n_mode==0 && t<200e6) v_init=v_init+1;              // 200 us of clock before the first command
				for(i=0;i<4;i=i+1) if(a[10] || i==ba) begin
					if(open[i] && t-act[i]<tRAS) v_ras=v_ras+1;
					if(t-wr[i]<tWR) v_wr=v_wr+1;
					open[i]=0; pre[i]=t;
				end
			end
			3'b001: begin
				n_ref=n_ref+1;
				for(i=0;i<4;i=i+1) if(open[i] || t-pre[i]<tRP) v_open=v_open+1;
				if(n_mode && n_ref>9 && t-ref_t>maxref) maxref=t-ref_t;
				ref_t=t;
			end
			3'b011: begin
				n_act=n_act+1;
				if(!n_mode) v_init=v_init+1;
				if(open[ba] || t-pre[ba]<tRP) v_rp=v_rp+1;
				if(t-act[ba]<tRC) v_rc=v_rc+1;
				if(t-lastact<tRRD) v_rrd=v_rrd+1;
				act[ba]=t; lastact=t; open[ba]=1; row[ba]=a;
			end
			3'b101: begin
				n_rd=n_rd+1; ix={ba,row[ba],a[8:0]};
				if(t-act[ba]<tRCD) v_rcd=v_rcd+1;
				if(!open[ba]) v_closed=v_closed+1;
				if(a[10] || a[9]) v_ap=v_ap+1;                         // no auto precharge, and 32 MB only
				p0=mem[ix[AB-1:0]]; v0=1;
			end
			3'b100: begin
				n_wr=n_wr+1; ix={ba,row[ba],a[8:0]};
				if(t-act[ba]<tRCD) v_rcd=v_rcd+1;
				if(!open[ba] || ^dq===1'bx) v_closed=v_closed+1;
				if(a[10] || a[9]) v_ap=v_ap+1;
				if(!a[11]) mem[ix[AB-1:0]][ 7:0]=dq[ 7:0];
				if(!a[12]) mem[ix[AB-1:0]][15:8]=dq[15:8];
				wr[ba]=t;
			end
			default: v_init=v_init+1;
		endcase
	end
end

task rep(input [63:0] n);
	$display("  %s ACT %0d RD %0d WR %0d PRE %0d REF %0d, longest refresh gap %0.2f us | tRCD %0d tRP %0d tRC %0d tRAS %0d tRRD %0d tWR %0d tRFC %0d REF-with-open-bank %0d closed-bank-or-X %0d auto-precharge %0d start-up %0d tMRD %0d",
		n, n_act, n_rd, n_wr, n_pre, n_ref, maxref/1e6, v_rcd, v_rp, v_rc, v_ras, v_rrd, v_wr, v_rfc, v_open, v_closed, v_ap, v_init, v_mrd);
endtask
endmodule
