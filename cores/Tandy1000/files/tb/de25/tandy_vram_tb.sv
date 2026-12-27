// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/vram.sv against rtl/video/vram.v (renamed vram_de10): both outputs equal on every clock, once the words they
// show are written; the picture's port is not compared in the clocks around a write to its own address. See tandy_vram.sh.
`timescale 1ns/1ps

// what the two framework RAMs ask of Altera's macro: port A reads and writes, or port A writes and port B reads
module altera_syncram #(
	parameter operation_mode = "", ram_block_type = "", intended_device_family = "", lpm_type = "", init_file = "",
	parameter outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "", outdata_aclr_b = "", address_reg_b = "",
	parameter clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	parameter read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	parameter width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256
) (
	input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a,
	input wire wren_a, output logic [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output logic [width_b-1:0] q_b
);
	logic [width_a-1:0] m [0:numwords_a-1];
	initial if (outdata_reg_a == "CLOCK0" || outdata_reg_b == "CLOCK1") begin $display("an output register"); $display("BAD"); $finish; end
	always @(posedge clock0) begin
		if (wren_a) m[address_a] <= data_a;
		q_a <= wren_a ? ~data_a : m[address_a];       // DONT_CARE while writing: make it wrong
	end
	generate if (operation_mode == "DUAL_PORT") always @(posedge clock1) q_b <= m[address_b]; endgenerate
endmodule

module tandy_vram_tb;
	localparam AW = 8;
	logic clka = 1'b0, clkb = 1'b0;
	always #10 clka = ~clka;
	always #17.46 clkb = ~clkb;

	logic ena = 1'b0, wea = 1'b0, enb = 1'b0;
	logic [AW-1:0] addra = '0, addrb = '0;
	logic [7:0] dina = 8'd0;
	wire [7:0] qa0, qb0, qa1, qb1;
	vram_de10 #(.AW(AW)) r (.clka(clka), .ena(ena), .wea(wea), .addra(addra), .dina(dina), .douta(qa0), .clkb(clkb), .enb(enb),
		.web(1'b0), .addrb(addrb), .dinb(8'd0), .doutb(qb0));
	vram      #(.AW(AW)) d (.clka(clka), .ena(ena), .wea(wea), .addra(addra), .dina(dina), .douta(qa1), .clkb(clkb), .enb(enb),
		.web(1'b0), .addrb(addrb), .dinb(8'd0), .doutb(qb1));

	int n = 200000, bad = 0, ca = 0, cb = 0, holds = 0;
	bit fill = 1, seen_a = 0, ok_b = 0;
	realtime last_wr = 0;
	logic [AW-1:0] last_ad = '0;

	// port A: every word is written first, then reads, writes and idle clocks at random
	initial begin
		void'($value$plusargs("n=%d", n));
		for (int i = 0; i < 2**AW; i++) begin @(negedge clka); ena = 1'b1; wea = 1'b1; addra = AW'(i); dina = 8'($urandom); end
		@(negedge clka) ena = 1'b0;
		@(negedge clka) fill = 0;
		repeat (n) begin
			@(negedge clka);
			if (seen_a) begin
				ca++;
				if (!ena || wea) holds++;
				if (qa0 !== qa1) begin bad++; if (bad < 10) $display("port A at %0t: %h, upstream %h", $realtime, qa1, qa0); end
			end
			if (ena && !wea) seen_a = 1;
			ena = ($urandom & 3) != 0; wea = ($urandom & 3) == 0; addra = AW'($urandom); dina = 8'($urandom);
		end
		$display("%0d compared on port A (%0d in a hold), %0d on port B, %0d mismatches", ca, holds, cb, bad);
		if (bad == 0 && holds > n / 8 && cb > n / 8) $display("OK"); else $display("BAD");
		$finish;
	end
	always @(posedge clka) if (ena & wea) begin last_wr <= $realtime; last_ad <= addra; end
	always @(negedge clkb) if (!fill) begin
		// a read that met a write to its address has no defined value on either device
		if (ok_b) begin
			cb++;
			if (qb0 !== qb1) begin bad++; if (bad < 10) $display("port B at %0t: %h, upstream %h", $realtime, qb1, qb0); end
		end
		enb = ($urandom & 3) != 0; addrb = AW'($urandom);
	end
	logic near;
	always @(posedge clkb) if (!fill && enb) begin
		near = (ena && wea && addra == addrb) || (last_ad == addrb && $realtime - last_wr < 25.0);
		ok_b <= !near;
	end
endmodule
