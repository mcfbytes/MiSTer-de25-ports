// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tgfx_sdram.sh: rtl/sdram.v's DE25 form (dut) and its DE10 text (old) on one stream of requests, each on its
// own strict chip model. The requests come from HUC6280.vhd's clock counter, RDY and strobes as emu wires them, with a
// random CPU in place of the core: fast and slow cycles, VDC stalls, ROM reads, CD RAM reads and writes, downloads.
`timescale 1ps/1ps
module tgfx_sdram_tb;
parameter PH    = 6747;       // SDRAM_CLK's phase, ps
parameter N     = 40000;      // CPU cycles
parameter RESETS = 6;
parameter SEED  = 1;
localparam T = 11640;

reg clk = 1, clk_ph = 0, sys = 1, div = 0;
always #(T/2) clk = ~clk;
initial begin #(PH); clk_ph = 1; forever #(T/2) clk_ph = ~clk_ph; end
always @(posedge clk) begin div = ~div; sys = div; end   // clk_sys: every second clk_ram edge
integer s = SEED;

// --- the request side, on clk_sys ---
reg         init = 1, reset = 1, download = 0, rom_wr = 0;
reg  [15:0] wdata = 0;
reg  [24:0] waddr = 0;
reg   [4:0] cnt = 0;
reg         CPU_CE = 0, CPU_CER = 0, RDY = 1, vdc_q = 0, CS = 1, isvdc = 0;
reg         rd_n = 1, wr_n = 1, cdram = 0, ce_rom = 0, run = 0;
reg   [3:0] busy = 0;
reg  [21:0] A = 0;
reg   [7:0] cdo = 0, di = 0;
wire        rst = reset | download;
wire        rd = ~rd_n & ~rst, wr = ~wr_n & ~rst;
wire        EN = CPU_CE & RDY;
wire        rdy_n, rdy_o, ack_n, ack_o;
wire  [7:0] do_n, do_o;

localparam KW = 14;           // the test's addresses: 16 KB in each of the ROM and CD RAM areas
reg   [7:0] shadow [0:(2<<KW)-1];
reg         known  [0:(2<<KW)-1];
wire [KW:0] key = {cdram, A[KW-1:0]};
integer     reads = 0, wrong = 0, writes = 0, waits = 0, diffs = 0, cycles = 0, k, r;
integer     gap = 0, gaps [0:63];
initial begin
	for (k = 0; k < (2<<KW); k = k + 1) known[k] = 0;
	for (k = 0; k < 64; k = k + 1) gaps[k] = 0;
end

always @(posedge sys) begin
	run <= ~rst;
	ce_rom <= EN & ~rst;
	di <= do_n;
	CPU_CE <= 0;
	gap = gap + 1;
	if (rst) begin
		cnt <= 0; CPU_CER <= 0; RDY <= 1; vdc_q <= 0; busy <= 0; CS <= 0;
		rd_n <= 1; wr_n <= 1; isvdc <= 0; gap = 0;
	end
	else begin
		if ((cnt == 5 && CS) || (cnt == 23 && !CS)) begin
			if (rdy_n) begin cnt <= 0; CPU_CE <= 1; end
			else waits = waits + 1;
		end
		else cnt <= cnt + 1;
		CPU_CER <= (cnt == 1);
		if (CPU_CER) begin vdc_q <= isvdc; if (isvdc && !vdc_q) RDY <= 0; end
		else if (CPU_CE) begin RDY <= (busy == 0); if (busy != 0) busy <= busy - 1; end
		if (EN) begin
			if (cycles > 0) gaps[gap > 63 ? 63 : gap] = gaps[gap > 63 ? 63 : gap] + 1;
			gap = 0;
			cycles = cycles + 1;
			if (rd) begin
				reads = reads + 1;
				if (known[key] && di !== shadow[key]) begin
					wrong = wrong + 1;
					if (wrong < 5) $display("%0t: %h read as %h, written as %h", $time, key, di, shadow[key]);
				end
			end
			if (wr) begin writes = writes + 1; shadow[key] = cdo; known[key] = 1; end
			r = $random(s);
			CS <= (r[3:0] != 0);
			{rd_n, wr_n} <= 2'b11; isvdc <= 0;
			A <= {8'd0, 14'd0} | ($random(s) & (r[31] ? 22'h3FF : 22'h3FFF));
			cdram <= r[4]; cdo <= $random(s);
			if (r[8:5] < 9) begin if (r[4] && r[10:9] == 0) wr_n <= 0; else rd_n <= 0; end
			else if (r[8:5] < 13) begin isvdc <= 1; CS <= 1; busy <= (r[13:11] > 4) ? r[17:14] : 0; end
		end
	end
end

// registers with no initial value in the text: any value, as after configuration
initial begin dut.q = SEED * 5; old.q = SEED * 3; old.mode = 0; dut.wr = 0; old.wr = 0; dut.a = 0; old.a = 0; dut.bank = 0; old.bank = 0; end

// both controllers' answers where clk_sys samples them, from the first access on
always @(posedge sys) if (run && cycles > 1) begin
	if (rdy_n !== rdy_o || ack_n !== ack_o || (rdy_n && do_n !== do_o)) begin
		diffs = diffs + 1;
		if (diffs < 5) $display("%0t: rd_rdy %b %b we_ack %b %b dout %h %h (DE25, DE10)", $time, rdy_n, rdy_o, ack_n, ack_o, do_n, do_o);
	end
end

wire [24:0] ra = {3'b000 | cdram, A}, wa = download ? waddr : {3'b001, A};
wire [15:0] din = download ? wdata : {cdo, cdo};
wire        we = ~download & wr & ce_rom, re = rd & ce_rom;

wire [15:0] dq_n, dq_o;
wire [12:0] a_n, a_o;
wire  [1:0] ba_n, ba_o;
wire        ql_n, qh_n, cs_n, we_n, ras_n, cas_n, ck_n, cke_n, ql_o, qh_o, cs_o, we_o, ras_o, cas_o, ck_o, cke_o;

sdram dut(.SDRAM_DQ(dq_n), .SDRAM_A(a_n), .SDRAM_DQML(ql_n), .SDRAM_DQMH(qh_n), .SDRAM_BA(ba_n), .SDRAM_nCS(cs_n), .SDRAM_nWE(we_n),
	.SDRAM_nRAS(ras_n), .SDRAM_nCAS(cas_n), .SDRAM_CLK(ck_n), .SDRAM_CKE(cke_n), .init(init), .clk(clk), .clk_ph(clk_ph), .run(run),
	.clkref(ce_rom), .raddr(ra), .rd(re), .rd_rdy(rdy_n), .dout(do_n), .waddr(wa), .din(din), .we(we), .we_req(rom_wr), .we_ack(ack_n));
tgfx_sdram_model #(.WLOG(16)) chip_n(.clk(ck_n), .a(a_n), .ba(ba_n), .ncs(cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n),
	.dqml(ql_n), .dqmh(qh_n), .dq(dq_n));

// the DE10 text's clock is clk inverted, so its chip gets that board's kind of delays: a longer way to and from the pins
sdram_de10 old(.SDRAM_DQ(dq_o), .SDRAM_A(a_o), .SDRAM_DQML(ql_o), .SDRAM_DQMH(qh_o), .SDRAM_BA(ba_o), .SDRAM_nCS(cs_o), .SDRAM_nWE(we_o),
	.SDRAM_nRAS(ras_o), .SDRAM_nCAS(cas_o), .SDRAM_CLK(ck_o), .SDRAM_CKE(cke_o), .init(init), .clk(clk),
	.clkref(ce_rom), .raddr(ra), .rd(re), .rd_rdy(rdy_o), .dout(do_o), .waddr(wa), .din(din), .we(we), .we_req(rom_wr), .we_ack(ack_o));
tgfx_sdram_model #(.WLOG(16), .XRET(5000), .TAC(6000)) chip_o(.clk(ck_o), .a(a_o), .ba(ba_o), .ncs(cs_o), .nras(ras_o), .ncas(cas_o), .nwe(we_o),
	.dqml(ql_o), .dqmh(qh_o), .dq(dq_o));

// the shortest and longest distance from a REFRESH to what follows it, in clk_ram
time    t_ref = 0;
integer ref_min = 9999, ref_max = 0, ref_load = 0, g, n_ref = 0;
always @(posedge ck_n) if (!init && dut.mode == 0) begin
	if ({ras_n, cas_n, we_n} == 3'b011 || {ras_n, cas_n, we_n} == 3'b001) begin
		if (t_ref > 0) begin
			g = ($time - t_ref + T/2) / T;
			if (g < ref_min) ref_min = g;
		end
	end
	if ({ras_n, cas_n, we_n} == 3'b001) begin
		if (t_ref > 0 && ($time - t_ref) / T > ref_max) ref_max = ($time - t_ref) / T;
		if (t_ref > 0 && download && ($time - t_ref) / T > ref_load) ref_load = ($time - t_ref) / T;
		t_ref = $time; n_ref = n_ref + 1;
	end
end

// the time between dout's or rd_rdy's last change and the clk_sys edge that samples it
time t_do = 0, t_rdy = 0, least = 64'd99999999;
always @(do_n) t_do = $time;
always @(rdy_n) t_rdy = $time;
always @(posedge sys) if (cycles > 1 && $time > 1000000) begin
	if ($time > t_do && $time - t_do < least) least = $time - t_do;
	if ($time > t_rdy && $time - t_rdy < least) least = $time - t_rdy;
end

integer i, j, n_dl = 0;
time    t_init;
initial begin
	#(300 * 64'd1000000);           // the board's wait before the first command (emu: sdram_wait)
	@(posedge clk) init <= 0; t_init = $time;
	#(20 * 64'd1000000);
	for (j = 0; j < RESETS; j = j + 1) begin
		// a download: words through we_req, paced as emu's ioctl_wait does
		@(posedge sys); download <= 1;
		repeat (20) @(posedge sys);
		for (i = 0; i < (j == 0 ? 2048 : 40 + $random(s) % 32); i = i + 1) begin
			waddr <= i * 2; wdata <= $random(s); rom_wr <= ~rom_wr;
			@(posedge sys); @(posedge sys);
			while (ack_n !== rom_wr || ack_o !== rom_wr) @(posedge sys);
			shadow[i*2] = wdata[7:0]; shadow[i*2+1] = wdata[15:8]; known[i*2] = 1; known[i*2+1] = 1; n_dl = n_dl + 1;
			if (j > 0) repeat ($random(s) & 7) @(posedge sys);   // the first download as fast as it goes
		end
		repeat (30 + ($random(s) & 63)) @(posedge sys);
		download <= 0; reset <= 1;
		repeat (1 + ($random(s) & 63)) @(posedge sys);
		reset <= 0;
		k = cycles;
		while (cycles < k + N / RESETS) @(posedge sys);
		reset <= 1; repeat (4) @(posedge sys);
	end
	$display("cycles %0d reads %0d (wrong %0d) CD RAM writes %0d download words %0d wait clocks %0d; DE25 and DE10 answers differ on %0d clocks",
		cycles, reads, wrong, writes, n_dl, waits, diffs);
	$write("clk_sys between CPU cycles:");
	for (k = 0; k < 64; k = k + 1) if (gaps[k] > 0) $write(" %0d:%0d", k, gaps[k]);
	$display("\nREFRESH to the next ACTIVE or REFRESH: %0d clk_ram at least; between REFRESHes at most %0d (%0d in a download); %0d REFRESHes in %0d us",
		ref_min, ref_max, ref_load, n_ref, ($time - t_init) / 1000000);
	$display("dout and rd_rdy change %0d ps at least before the clk_sys edge", least);
	chip_n.report("DE25"); chip_o.report("DE10");
	if (chip_n.v_trcd + chip_n.v_trp + chip_n.v_trc + chip_n.v_trfc + chip_n.v_trrd + chip_n.v_setup + chip_n.v_hold + chip_n.v_noact +
	    chip_n.v_actopen + chip_n.v_refopen + chip_n.v_dqclash + chip_n.v_trp_ref + wrong + diffs == 0 && chip_n.n_mode == 1 && chip_n.n_pre == 1 &&
	    chip_n.n_ref_pre_mrs >= 2 && reads > N / 4 && n_ref * 7 > ($time - t_init) / 1000000 && ref_load < 670)
		$display("PASS tgfx_sdram seed %0d phase %0d", SEED, PH);
	else $display("FAIL tgfx_sdram seed %0d phase %0d", SEED, PH);
	$finish;
end
endmodule

// the DE10's clock forwarder: datain_h 0, datain_l 1, so the pin is outclock inverted
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1) (input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
