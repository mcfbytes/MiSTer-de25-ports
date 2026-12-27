// SPDX-License-Identifier: GPL-3.0-or-later
// The core's memories on this board against what the DE10's give (msx_ram.sh builds it): spram and dpram of
// de25/rtl/msx_ram_a5.sv, the SCC's wave_ram of rtl/peripheral/SOUND/scc_wave.sv. Random traffic, compared on every clock.
`timescale 1ns/1ps
// The RAM block: like an Agilex 5 one it promises nothing on the clock after a write (~data here)
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
initial for (int i = 0; i < numwords_a; i++) mem[i] = 0;
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? ~data_a : mem[address_a]; end
endmodule

module msx_ram_tb;
bit clk = 0; always #5 clk = ~clk;
int errors = 0, n = 0;
logic [7:0] aa = 0, ab = 0, da = 0, db = 0; logic wa = 0, wb = 0;
wire  [7:0] sq, dqa, dqb, qa_de25, qb_de25, qa_de10, qb_de10;
spram #(.addr_width(8)) s (.clock(clk), .address(aa), .data(da), .wren(wa), .q(sq));
dpram #(.addr_width(8)) d (.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(dqa),
	.address_b(ab), .data_b(db), .wren_b(wb), .q_b(dqb));
wave_ram      w25 (.adr_a(aa), .adr_b(ab), .clk(clk), .we_a(wa), .data_a(da), .q_a(qa_de25), .q_b(qb_de25));
wave_ram_de10 w10 (.adr_a(aa), .adr_b(ab), .clk(clk), .we_a(wa), .data_a(da), .q_a(qa_de10), .q_b(qb_de10));

logic [7:0] rs [256], rd [256], es, ea, eb; bit va = 0, vb = 0;
initial begin
	for (int i = 0; i < 256; i++) begin rs[i] = 0; rd[i] = 0; w10.blkram[i] = 0; w25.mem_a[i] = 0; w25.mem_b[i] = 0; end
	#1;
	repeat (200000) begin
		@(posedge clk);
		if (wa) rs[aa] = da;
		es = rs[aa];                                       // one port: the written data, NEW_DATA on the DE10
		va = !(wb && ab == aa); vb = !(wa && ab == aa);    // two ports: the other port's write is undefined there too
		if (wa) rd[aa] = da;
		if (wb && !(wa && aa == ab)) rd[ab] = db;
		ea = rd[aa]; eb = rd[ab];
		#1 aa = 8'($urandom % 8); ab = 8'($urandom % 8); da = 8'($urandom); db = 8'($urandom);
		wa = $urandom % 3 == 0; wb = $urandom % 4 == 0 && !(wa && ab == aa);
		#1 n++;
		if (sq !== es) errors++;
		if (va && dqa !== ea) errors++;
		if (vb && dqb !== eb) errors++;
		#1;
		if (qa_de25 !== qa_de10 || qb_de25 !== qb_de10) errors++;
	end
	$display("%s msx_ram: %0d clocks, %0d differences", errors == 0 ? "PASS" : "FAIL", n, errors);
	$finish;
end
endmodule
