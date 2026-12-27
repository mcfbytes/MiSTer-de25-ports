// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv against a strict chip model, on the console's bus schedule (rtl/sv_top.sv) and the host's download.
// Edges are counted in clk from the clk_sys edge that ends sys_div = 0: the byte must be there after edge 7, to edge 16.
`timescale 1ps/1ps
module tb;
	real T, P, TCO, TPD; integer DIV, SLOT;
	reg clk=0; always #(T/2) clk=~clk;
	reg [1:0] div=0; reg clk_sys=0;
	always @(posedge clk) div <= div + 1;
	always @(posedge clk) clk_sys <= (div == 3) ? 1 : (div == 1) ? 0 : clk_sys;   // rises one delta after clk

	// Supervision.sv and sv_top.sv: sys_div, rom_read = ROM and not phi1, ref_slot = phi2 registered (SLOT 0)
	reg [1:0] sd=0; reg slot=0; reg flag=0, wr=0, dl=0, init=1; reg [24:0] ad=0; reg [7:0] din=0;
	always @(posedge clk_sys) begin sd <= #200 sd + 2'd1; slot <= #200 sd == (2 + SLOT) % 4; end
	wire rd = flag && sd != 0 && !dl;
	wire [7:0] q; wire busy;

	// the controller and its pins: TCO out, TPD back, the SDRAM clock at clk + P + TCO
	reg ph=0; always @(posedge clk) begin #(P) ph=1; end always @(posedge ph) begin #(T/2) ph=0; end
	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nwe,nras,ncas,cx;
	sdram dut(.SDRAM_DQ(DQ),.SDRAM_A(A),.SDRAM_BA(BA),.SDRAM_nWE(nwe),.SDRAM_nRAS(nras),.SDRAM_nCAS(ncas),.SDRAM_CLK(cx),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(init),.clk(clk),.clk_ph(ph),.ref_slot(slot),
		.ch0_addr(ad),.ch0_rd(rd),.ch0_wr(wr),.ch0_din(din),.ch0_dout(q),.ch0_busy(busy));
	wire cx_p; wire [2:0] c_p; wire [12:0] A_p; wire [1:0] BA_p; wire [15:0] D_p, dq_out_p, back;
	assign #(TCO) cx_p=cx; assign #(TCO) c_p={nras,ncas,nwe}; assign #(TCO) A_p=A; assign #(TCO) BA_p=BA;
	assign #(TCO) dq_out_p = dut.dq_out;
	wire oe = dut.dq_oe; reg oe_p=0; always @(oe) oe_p <= #(TCO) oe;
	assign D_p = oe_p ? dq_out_p : 16'hzzzz;
	wire [31:0] viol, refs; chip u1(.sck(cx_p),.cmd(c_p),.A(A_p),.BA(BA_p),.DQ(D_p),.viol(viol),.refs(refs));
	assign #(TPD) back = D_p;
	assign DQ = oe ? 16'hzzzz : back;

	reg [7:0] exp [0:8191]; reg [31:0] s=1; reg [12:0] cur=0; integer e=99, k, g, bad=0, reads=0, r0, r1;
	function [24:0] addr(input [12:0] i); addr = {8'd0, i[12:10], 4'd0, i[9:0]}; endfunction
	task rnd; s = s*1103515245 + 12345; endtask

	// the byte, on every clock from edge 7 to the edge that ends the cycle
	always @(posedge clk) e = e + 1;
	always @(negedge clk) if (flag && !dl && e >= 7 && e <= 15 && q !== exp[cur]) bad = bad + 1;

	// one CPU cycle (16 clk): MISS % of new addresses, else the other byte of the word or the next byte
	task cyc(input integer rom, input integer miss); begin
		while (sd != 0) begin @(posedge clk_sys); #300; end
		@(posedge clk_sys); e = 0; #200; rnd; flag = (s[30:24] % 100) < rom;
		if (flag) begin rnd; cur = (s[30:24] % 100) < miss ? s[23:11] : s[10] ? cur ^ 13'd1 : cur + 13'd1; ad = addr(cur); reads = reads + 1; end
		else ad = {s[24:0]} | 25'd1;
		#100;
	end endtask
	// one byte of the host's player, whatever ioctl_wait says; the next strobe is GAP clk_sys after this one
	task put(input [12:0] i, input integer gap); begin
		rnd; exp[i] = s[23:16]; @(posedge clk_sys); #200; ad = addr(i); din = exp[i]; wr = 1;
		@(posedge clk_sys); #200; wr = 0; repeat (gap - 2) @(posedge clk_sys);
	end endtask

	initial begin
		if(!$value$plusargs("T=%f",T)) T=15625; if(!$value$plusargs("P=%f",P)) P=11500;
		if(!$value$plusargs("TCO=%f",TCO)) TCO=3000; if(!$value$plusargs("TPD=%f",TPD)) TPD=2000;
		if(!$value$plusargs("DIV=%d",DIV)) DIV=1; if(!$value$plusargs("SLOT=%d",SLOT)) SLOT=0;
		repeat(20) @(posedge clk); init=0; dl=1;
		#215000000;
		u1.chkref=1; u1.worst=0;
		// the fastest player, its strobes on each phase of sys_div in turn (5 mod 4 = 1), then any gap
		for (k=0;k<8192;k=k+1) put(k, 5);
		for (k=0;k<4096/DIV;k=k+1) begin rnd; g = 5 + s[18:16]; rnd; put(s[23:11], g); end
		repeat(8) @(posedge clk_sys); dl=0;
		for (k=0;k<8192;k=k+1) begin cyc(0,0); cur = k; flag = 1; ad = addr(cur); reads = reads + 1; end   // every byte
		for (k=0;k<20000/DIV;k=k+1) cyc(70, 40);
		for (k=0;k<10000/DIV;k=k+1) cyc(100, 100);
		r0 = refs; for (k=0;k<12000/DIV;k=k+1) cyc(0, 0);   // a program in work RAM, 3 ms
		r1 = refs; for (k=0;k<4000/DIV;k=k+1) cyc(100, 0);  // a loop over neighbouring bytes
		flag=0; repeat(4) @(posedge clk_sys);
		$display("T=%0.0f P=%0.0f rt=%0.0f: bad clocks %0d in %0d reads, viol %0d, refreshes %0d (RAM code %0d), longest gap %0.1f us",
			T,P,TCO+TPD,bad,reads,viol,refs,r1-r0,u1.worst/1e6);
		if (bad==0 && viol==0 && reads>8192 && u1.worst < 62500000.0) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
