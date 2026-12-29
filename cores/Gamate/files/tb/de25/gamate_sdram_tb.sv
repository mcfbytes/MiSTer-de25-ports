// SPDX-License-Identifier: GPL-3.0-or-later
// The core's SDRAM controller (de25/rtl/gamate_sdram.sv) against a strict chip model: the console's read every 16
// clocks with its deadline, downloads at the fastest rate of the host's player and with pauses, code without repeats.
`timescale 1ps/1ps
module tb;
	real T, P, TCO, TPD;
	reg clk=0; always #(T/2) clk=~clk;
	reg clk_sys=0; always @(posedge clk) clk_sys <= ~clk_sys;    // every second clk edge, one delta after it

	reg init=1; reg [24:0] ad=0; reg rd=0, wr=0; reg [7:0] din=0;
	wire [7:0] q; wire busy;
	// the controller's pins: TCO out, TPD back, the SDRAM clock at clk + P + TCO
	reg ph=0; always @(posedge clk) begin #(P) ph=1; end always @(posedge ph) begin #(T/2) ph=0; end
	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nwe,nras,ncas,cx;
	sdram dut(.SDRAM_DQ(DQ),.SDRAM_A(A),.SDRAM_BA(BA),.SDRAM_nWE(nwe),.SDRAM_nRAS(nras),.SDRAM_nCAS(ncas),.SDRAM_CLK(cx),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(init),.clk(clk),.clk_ph(ph),
		.ch0_addr(ad),.ch0_rd(rd),.ch0_wr(wr),.ch0_din(din),.ch0_dout(q),.ch0_busy(busy));
	wire cx_p; wire [2:0] c_p; wire [12:0] A_p; wire [1:0] BA_p; wire [15:0] D_p;
	assign #(TCO) cx_p=cx; assign #(TCO) c_p={nras,ncas,nwe}; assign #(TCO) A_p=A; assign #(TCO) BA_p=BA;
	wire oe = dut.dq_oe; reg oe_p=0; always @(oe) oe_p <= #(TCO) oe;
	wire [15:0] dq_out_p; assign #(TCO) dq_out_p = dut.dq_out;
	assign D_p = oe_p ? dq_out_p : 16'hzzzz;
	wire [31:0] viol, refs; chip u1(.sck(cx_p),.cmd(c_p),.A(A_p),.BA(BA_p),.DQ(D_p),.viol(viol),.refs(refs));
	wire [15:0] back; assign #(TPD) back = D_p;
	assign DQ = oe ? 16'hzzzz : back;

	reg [7:0] exp [0:8191]; integer k, r0, DIV, w, bad=0, late=0, reads=0; reg [31:0] s=1; reg [12:0] cur=0;
	real w_down=0, w_run=0;
	// 8 KB spread over every address bit the core has (512 KB)
	function [24:0] addr(input [12:0] i); addr = {6'd0, i[12:10], i[2:0]^i[12:10], i[9:3], 3'd0, i[2:0]}; endfunction
	task rnd; s = s*1103515245 + 12345; endtask
	// one CPU cycle from clk edge 0 (a clk_sys edge): the address moves and rd rises, open_bus takes q at edge 8, the
	// CPU at edge 16, rd is low from 14 to 16 (gamate_top.sv: rom_read = ~phi1)
	task cyc(input [12:0] i); begin
		#200 ad = addr(i); rd = 1; reads = reads + 1;
		repeat (4) @(posedge clk_sys);
		if (q !== exp[i]) late = late + 1;
		repeat (3) @(posedge clk_sys); #200 rd = 0;
		@(posedge clk_sys); if (q !== exp[i]) bad = bad + 1;
	end endtask
	// one byte of a download; WAITS: the player's rule, 5 clocks with ioctl_wait low; without: a byte each 5 clk_sys
	task put(input [12:0] i, input waits); begin
		rnd; exp[i] = s[23:16]; #200 ad = addr(i); din = exp[i]; wr = 1;
		@(posedge clk_sys); #200 wr = 0; w = 1;
		while (w < 5) begin @(posedge clk_sys); w = (waits && busy) ? 0 : w + 1; end
	end endtask
	initial begin
		if(!$value$plusargs("DIV=%d",DIV)) DIV=1;
		if(!$value$plusargs("T=%f",T)) T=28197; if(!$value$plusargs("P=%f",P)) P=9500;
		if(!$value$plusargs("TCO=%f",TCO)) TCO=3000; if(!$value$plusargs("TPD=%f",TPD)) TPD=2000;
		repeat(20) @(posedge clk); init=0;
		#1000000; if (!busy) begin $display("FAIL: not busy while starting up"); bad=bad+1000; end
		// a byte written during start-up must wait and land
		@(posedge clk_sys); put(0, 1);
		if (busy) begin $display("FAIL: still busy"); bad=bad+1000; end
		u1.chkref=1; u1.worst=0;
		for (k=1;k<4096;k=k+1) put(k, 1);
		for (k=4096;k<8192;k=k+1) put(k, 0);
		// the host stalls for 2 ms in the middle of a download
		#(2000000000.0/DIV) @(posedge clk_sys); put(5, 1);
		repeat(20) @(posedge clk_sys); w_down=u1.worst; u1.worst=0;
		// the console starts, first at a phase of its own
		#200 rd=1; repeat(3) @(posedge clk_sys); #200 rd=0; @(posedge clk_sys);
		for (k=0;k<8192;k=k+1) cyc(k);
		for (k=0;k<40000/DIV;k=k+1) begin rnd; cur = s[30:29]==0 ? s[28:16] : s[30:29]==1 ? cur : cur+1; cyc(cur); end
		r0=refs;
		// never the same word twice running: every refresh here is one the controller forced
		for (k=0;k<40000/DIV;k=k+1) begin cur = cur + 13'd2; cyc(cur); end
		w_run=u1.worst;
		$display("T=%0.0f P=%0.0f rt=%0.0f: bad %0d late %0d of %0d, viol %0d, refreshes %0d (%0d with no repeats), longest gap %0.2f us download, %0.2f us running",
			T,P,TCO+TPD,bad,late,reads,viol,refs,refs-r0,w_down/1e6,w_run/1e6);
		if (bad==0 && late==0 && viol==0 && w_down < 7812500.0 && w_run < 7812500.0) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
