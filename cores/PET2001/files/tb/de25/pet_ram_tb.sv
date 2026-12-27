// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/pet_ram_a5.sv and pet_drive_ram_a5.sv: the right word, 1 clock after the address (dpram) or 2 (ieeedrv_*).
// An address that the other port writes in the same clock is not compared: undefined on both boards. (tb/de25/pet_bench.sh ram)
`timescale 1ns/1ps
module pet_ram_tb;
bit clk = 0; always #5 clk = ~clk;
int errors = 0, n = 0;
logic [7:0] aa = 0, ab = 0, da = 0, db = 0; logic wa = 0, wb = 0;
wire [7:0] pa, pb, ia, ib, ra, ma, mb;
dpram #(.addr_width(8)) p (.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(pa), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(pb));
dpram #(.addr_width(8), .mem_init_file("ram_tb.hex")) i (.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ia),
	.address_b(ab), .data_b(8'd0), .wren_b(1'b0), .q_b(ib));
ieeedrv_rom #(8, 8, 256, "ram_tb.hex") r (.clock_a(clk), .address_a(aa), .data_a(8'd0), .wren_a(1'b0), .q_a(ra),
	.clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b());
ieeedrv_mem #(8, 8) m (.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ma),
	.clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(mb));
logic [7:0] tp [256], ti [256], tr [256], tm [256];
logic [8:0] ep, eq, ei, ej, er, em, en, er1, em1, en1;   // bit 8: compare it
initial begin
	for (int k = 0; k < 256; k++) begin tp[k] = 0; tm[k] = 0; end
	$readmemh("ram_tb.hex", ti); $readmemh("ram_tb.hex", tr);
	for (int k = 0; k < 256; k++) begin p.plain.ram.mem[k] = 0; m.ram.mem[k] = 0; end
	{er1, em1, en1} = '0;
	repeat (200000) begin
		@(posedge clk);
		er = er1; em = em1; en = en1;
		if (wa) begin tp[aa] = da; tm[aa] = da; ti[aa] = da; end
		if (wb) begin tp[ab] = db; tm[ab] = db; tr[ab] = db; end
		ep = {!(wb && ab == aa), tp[aa]}; eq = {!(wa && ab == aa), tp[ab]};
		ei = {!wa, ti[aa]};               ej = {!(wa && ab == aa), ti[ab]};
		er1 = {!(wb && ab == aa), tr[aa]}; em1 = {!(wb && ab == aa), tm[aa]}; en1 = {!(wa && ab == aa), tm[ab]};
		#1;
		if (ep[8] && pa !== ep[7:0]) errors++;
		if (eq[8] && pb !== eq[7:0]) errors++;
		if (ei[8] && ia !== ei[7:0]) errors++;
		if (ej[8] && ib !== ej[7:0]) errors++;
		if (n > 1) begin
			if (er[8] && ra !== er[7:0]) errors++;
			if (em[8] && ma !== em[7:0]) errors++;
			if (en[8] && mb !== en[7:0]) errors++;
		end
		n++;
		aa = 8'($urandom % 16); ab = 8'($urandom % 16); da = 8'($urandom); db = 8'($urandom);
		wa = $urandom % 3 == 0; wb = $urandom % 3 == 0 && !(wa && aa == ab);
	end
	$display("%s pet_ram: %0d clocks, %0d errors", errors == 0 ? "PASS" : "FAIL", n, errors);
	$finish;
end
endmodule
