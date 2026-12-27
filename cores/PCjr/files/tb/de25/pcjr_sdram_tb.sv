// SPDX-License-Identifier: GPL-3.0-or-later
// RAM.sv with KFSDRAM.sv: the DE25 text drives a strict model of the board's chip (IS42VM16320G-6 at 50 MHz, CL 2); the
// DE10 text gets the same bus and the same data, and every output must be equal on every clock. See pcjr_sdram.sh.
`timescale 1ns/1ps

module chip (input wire clk, input wire cke, input wire cs, input wire ras, input wire cas, input wire we,
	input wire [12:0] a, input wire [1:0] ba, input wire [1:0] dqm, input wire [15:0] d, input wire [15:0] d_z,
	output logic [15:0] q);
	localparam real TRCD = 18.0, TRP = 18.0, TRAS = 42.0, TRC = 60.0, TRFC = 80.0, TWR = 15.0, TAC = 6.0, TOH = 2.5;
	logic [15:0] mem [int];
	bit open [4];
	logic [12:0] row [4];
	real t_act [4], t_pre [4], t_wr [4], t_ref = -1.0e6, t_mrs = -1.0e6, t_up = -1.0, now, gap = 0.0;
	int errors = 0, refs = 0, writes = 0, masked = 0, reads = 0;
	bit ready = 0;
	int key, bnk;
	logic [15:0] w;

	task automatic fail(input string s);
		errors++;
		if (errors < 20) $display("chip error at %0t: %s", $realtime, s);
	endtask
	task automatic drive(input logic [15:0] v);
		#(20.0 + TAC) q = v;          // CL 2: out of the second edge, one clock and tAC after the READ's
		#(20.0 + TOH - TAC) if (q === v) q = 16'hDEAD;
	endtask
	initial begin
		q = 16'hDEAD;
		foreach (open[i]) begin open[i] = 0; t_act[i] = -1.0e6; t_pre[i] = -1.0e6; t_wr[i] = -1.0e6; end
	end

	always @(posedge clk) begin
		now = $realtime;
		bnk = int'(ba);
		if (!cke || cs) begin end
		else begin
			if (t_up < 0.0) t_up = now;
			if ({ras, cas, we} != 3'b111) begin
				if (now - t_up < 199900.0) fail("a command before 200 us");
				if (now - t_mrs < 39.0) fail("tMRD");
				if (now - t_ref < TRFC) fail($sformatf("tRFC %.1f", now - t_ref));
			end
			case ({ras, cas, we})
			3'b011: begin                                 // ACTIVE
				if (!ready) fail("ACTIVE before the mode register");
				if (open[bnk]) fail("ACTIVE on an open bank");
				if (now - t_pre[bnk] < TRP) fail("tRP to ACTIVE");
				if (now - t_act[bnk] < TRC) fail("tRC");
				open[bnk] = 1; row[bnk] = a; t_act[bnk] = now;
			end
			3'b101, 3'b100: begin                         // READ, WRITE
				if (!open[bnk]) fail("a column on a closed bank");
				if (now - t_act[bnk] < TRCD) fail("tRCD");
				if (a[10]) fail("auto-precharge");
				if (a[9]) fail("column bit 9 set");
				key = {5'd0, ba, row[bnk], a[9:0]} & 32'h01FFFFFF;
				w = mem.exists(key) ? mem[key] : 16'hBEEF;
				if (we) begin
					reads++;
					if (dqm != 2'b00) w = 16'hDEAD;       // DQM at the READ's edge masks its CL 2 data
					fork drive(w); join_none
				end else begin
					writes++;
					t_wr[bnk] = now;
					if (d_z != 16'd0) fail("a data pin not driven at a WRITE");
					if (dqm == 2'b11) masked++;
					if (!dqm[0]) w[7:0] = d[7:0];
					if (!dqm[1]) w[15:8] = d[15:8];
					if (dqm != 2'b11) mem[key] = w;
				end
			end
			3'b010: for (int i = 0; i < 4; i++) if (a[10] || i == bnk) begin        // PRECHARGE
				if (open[i] && now - t_act[i] < TRAS) fail("tRAS");
				if (open[i] && now - t_wr[i] < TWR) fail("tWR");
				if (open[i] || now - t_pre[i] > TRP) t_pre[i] = now;
				open[i] = 0;
			end
			3'b001: begin                                 // REFRESH
				foreach (open[i]) if (open[i] || now - t_pre[i] < TRP) fail("REFRESH on an open bank, or tRP");
				if (ready && now - t_ref > gap) gap = now - t_ref;
				refs++; t_ref = now;
			end
			3'b000: begin                                 // MODE
				foreach (open[i]) if (open[i] || now - t_pre[i] < TRP) fail("MODE on an open bank, or tRP");
				if (refs < 8) fail($sformatf("%0d refreshes before MODE", refs));
				if ({ba, a} != 15'h0020) fail("mode register");
				ready = 1; t_mrs = now;
			end
			default: ;
			endcase
		end
	end
endmodule

module pcjr_sdram_tb;
	real phase = 16.016;
	int n = 200000, seed = 1;
	logic clk = 1'b0, mclk = 1'b0;
	always #10 clk = ~clk;
	// the chip's clock: the PLL's phase and 1 ns more than the data pins' 3 ns have less
	initial begin
		void'($value$plusargs("phase=%f", phase));
		#(10.0 + phase + 1.0);
		forever begin mclk = 1'b1; #10 mclk = 1'b0; #10; end
	end

	logic reset = 1'b1, reset_10 = 1'b1;
	logic [19:0] address = 20'd0;
	logic [7:0] wdata = 8'd0;
	logic rd_n = 1'b1, wr_n = 1'b1;
	wire idle_bus = rd_n & wr_n;
	logic [6:0] map_ems [0:3];
	initial foreach (map_ems[i]) map_ems[i] = 7'd0;

	wire init_a, rdy_a, sel_a, cke_a, cs_a, ras_a, cas_a, we_a, dqml_a, dqmh_a;
	wire init_b, rdy_b, sel_b, cke_b, cs_b, ras_b, cas_b, we_b, dqml_b, dqmh_b, io_b;
	wire [7:0] dout_a, dout_b;
	wire [12:0] a_a, a_b;
	wire [1:0] ba_a, ba_b;
	wire [15:0] dq_a, dq_b, io_a, q, q_d;
	assign #4 q_d = q;                      // the way back to the FPGA

`define BUS .clock(clk), .enable_sdram(1'b1), .address(address), .internal_data_bus(wdata), .memory_read_n(rd_n), \
	.memory_write_n(wr_n), .no_command_state(idle_bus), .sdram_dq_in(q_d), .map_ems(map_ems), .ems_b1(1'b0), .ems_b2(1'b0), \
	.ems_b3(1'b0), .ems_b4(1'b0), .bios_protect_flag(2'b00), .tandy_bios_flag(1'b0), .enable_a000h(1'b0), \
	.wait_count_clk_en(1'b1), .ram_read_wait_cycle(2'd0), .ram_write_wait_cycle(2'd0), .ram_size(4'd8), .cold_boot(1'b0)
	RAM_de25 a (`BUS, .reset(reset), .initilized_sdram(init_a), .data_bus_out(dout_a), .memory_access_ready(rdy_a),
		.ram_address_select_n(sel_a), .sdram_address(a_a), .sdram_cke(cke_a), .sdram_cs(cs_a), .sdram_ras(ras_a),
		.sdram_cas(cas_a), .sdram_we(we_a), .sdram_ba(ba_a), .sdram_dq_out(dq_a), .sdram_dq_io(io_a), .sdram_ldqm(dqml_a),
		.sdram_udqm(dqmh_a));
	RAM_de10 b (`BUS, .reset(reset_10), .initilized_sdram(init_b), .data_bus_out(dout_b), .memory_access_ready(rdy_b),
		.ram_address_select_n(sel_b), .sdram_address(a_b), .sdram_cke(cke_b), .sdram_cs(cs_b), .sdram_ras(ras_b),
		.sdram_cas(cas_b), .sdram_we(we_b), .sdram_ba(ba_b), .sdram_dq_out(dq_b), .sdram_dq_io(io_b), .sdram_ldqm(dqml_b),
		.sdram_udqm(dqmh_b));

	wire [53:0] pins = {cke_a, cs_a, ras_a, cas_a, we_a, a_a, ba_a, dqmh_a, dqml_a, dq_a, io_a};
	wire [53:0] pins_d;
	assign #3 pins_d = pins;
	chip u_chip (.clk(mclk), .cke(pins_d[53]), .cs(pins_d[52]), .ras(pins_d[51]), .cas(pins_d[50]), .we(pins_d[49]),
		.a(pins_d[48:36]), .ba(pins_d[35:34]), .dqm(pins_d[33:32]), .d(pins_d[31:16]), .d_z(pins_d[15:0]), .q(q));

	int bad = 0, compared = 0, checked = 0;
	logic live = 1'b0;
	wire [48:0] out_a = {rdy_a, sel_a, dout_a, cke_a, cs_a, ras_a, cas_a, we_a, a_a, ba_a, dqmh_a, dqml_a, dq_a, io_a[0]};
	wire [48:0] out_b = {rdy_b, sel_b, dout_b, cke_b, cs_b, ras_b, cas_b, we_b, a_b, ba_b, dqmh_b, dqml_b, dq_b, io_b};
	always @(negedge clk) if (live) begin
		compared++;
		if (out_a !== out_b || io_a !== {16{io_b}}) begin
			bad++;
			if (bad < 10) $display("differs at %0t: de25 %h io %h, de10 %h", $realtime, out_a, io_a, out_b);
		end
	end

	logic [7:0] shadow [int];
	function automatic int r(input int lo, input int hi); return lo + int'($urandom % 32'(hi - lo + 1)); endfunction

	task automatic access(input bit wr, input logic [19:0] ad, input logic [7:0] d, input int hold, input bit whole, input int gap);
		int t = 0;
		repeat (gap) @(posedge clk);
		#1 address = ad; wdata = d;
		if (gap > 2) repeat (2) @(posedge clk);
		#1 if (wr) wr_n = 1'b0; else rd_n = 1'b0;
		repeat (hold) @(posedge clk);
		while (whole && !rdy_a) begin
			@(posedge clk); #1;
			if (++t > 200) begin bad++; $display("no READY at %0t", $realtime); break; end
		end
		if (whole && !wr && shadow.exists(int'(ad))) begin
			checked++;
			if (dout_a !== shadow[int'(ad)]) begin
				bad++;
				if (bad < 10) $display("read %h: %h, expected %h", ad, dout_a, shadow[int'(ad)]);
			end
		end
		if (wr && whole) shadow[int'(ad)] = d;
		else if (wr) shadow.delete(int'(ad));
		#1 wr_n = 1'b1; rd_n = 1'b1;
	endtask

	function automatic logic [19:0] pick();
		// three quarters from 1240 addresses, so that most of those reads meet a word this bench wrote
		logic [19:0] x = {4'(r(0, 9)), 7'(r(0, 3) == 0 ? r(0, 127) : 41 * r(0, 3)), 4'd0, 5'(r(1, 31))};
		return (r(0, 7) == 0) ? {4'hF, x[15:0]} : x;
	endfunction

	initial begin
		void'($value$plusargs("n=%d", n));
		void'($value$plusargs("seed=%d", seed));
		void'($urandom(seed));
		repeat (10) @(posedge clk);
		#1 reset = 1'b0;
		// the DE25 text has 48 clocks more of start-up refreshes: from here on the two run together
		repeat (48) @(posedge clk);
		#1 reset_10 = 1'b0;
		wait (init_a & init_b);
		repeat (4) @(posedge clk);
		live = 1'b1;
		access(1'b1, 20'h00000, 8'h5A, 14, 1'b1, 4);
		for (int i = 0; i < n; i++)
			case (r(0, 9))
			0, 1, 2:  access(1'b1, pick(), 8'(r(0, 255)), r(12, 24), 1'b1, r(4, 40));
			3, 4, 5:  access(1'b0, pick(), 8'd0, r(12, 24), 1'b1, r(4, 40));
			6, 7, 8:  access(r(0, 1) != 0, pick(), 8'(r(0, 255)), r(1, 14), 1'b0, r(1, 6));   // strobes cut short
			default: if (r(0, 9) == 0) access(1'b0, 20'h00000, 8'd0, 20, 1'b1, r(380, 900));     // a halted machine
			endcase
		access(1'b0, 20'h00000, 8'd0, 20, 1'b1, 10);
		$display("%0d clocks compared, %0d reads checked; chip: %0d reads, %0d writes (%0d masked), %0d refreshes, longest gap %.0f ns, %0d errors",
			compared, checked, u_chip.reads, u_chip.writes, u_chip.masked, u_chip.refs, u_chip.gap, u_chip.errors);
		if (u_chip.masked == 0) begin bad++; $display("the write that only DQM stops was never reached"); end
		if (checked < n / 10) begin bad++; $display("too few reads checked"); end
		if (u_chip.gap > 8400.0) begin bad++; $display("refresh gap"); end
		if (bad + u_chip.errors == 0) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
