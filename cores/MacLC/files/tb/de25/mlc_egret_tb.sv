// SPDX-License-Identifier: GPL-3.0-or-later
// The Egret with its own ROM, under random traffic on the VIA's lines, ADB, a PRAM load and a reset. Every output goes to
// a file, clock by clock; mlc_egret.sh compares the file of the DE10-Nano's text with the DE25-Nano's.
`timescale 1ns/1ps
module tb;
reg clk = 0; always #15.385 clk = ~clk;
reg        reset = 1, tip = 0, back = 0, cb2 = 1, line = 1, ld = 0, rdy = 0;
reg  [7:0] la = 0, ldat = 0, sa = 0;
reg [31:0] r = 32'h1234_5678;                   // the same sequence in both builds
wire       treq, byteack, cb1, cb2o, cb2oe, irq, adbo, r68, nmi, wstb, cen, ptd, hsd, dtr, dtip, dba, run;
wire       adb = ~adbo & line;                  // the wired-AND line, as dataController_top.sv feeds it back
wire [7:0] pb, pboe, sd, dpb, dpc;
egret_wrapper u (.clk(clk), .clk8_en(1'b0), .reset(reset), .timestamp(33'h0_6900_0000), .via_tip(tip), .via_byteack_in(back),
	.cuda_treq(treq), .cuda_byteack(byteack), .cuda_cb1(cb1), .via_cb2_in(cb2), .cuda_cb2(cb2o), .cuda_cb2_oe(cb2oe),
	.via_sr_read(1'b0), .via_sr_write(1'b0), .via_sr_ext_clk(1'b1), .via_sr_dir(1'b0), .cuda_sr_irq(irq), .cuda_portb(pb),
	.cuda_portb_oe(pboe), .adb_data_in(adb), .adb_data_out(adbo), .reset_680x0(r68), .nmi_680x0(nmi), .pram_load_wr(ld),
	.pram_load_addr(la), .pram_load_data(ldat), .pram_save_addr(sa), .pram_save_data(sd), .pram_wr_stb(wstb),
	.pram_ready(rdy), .dbg_cen(cen), .dbg_port_test_done(ptd), .dbg_handshake_done(hsd), .dbg_treq(dtr), .dbg_tip_in(dtip),
	.dbg_byteack_in(dba), .dbg_pb_out(dpb), .dbg_pc_out(dpc), .dbg_cpu_running(run));

integer f, n = 0, c = 0, moves = 0, rel = 0; reg lr = 1;
reg [7:0] lpb = 0;
string name;
initial begin
	if(!$value$plusargs("OUT=%s", name)) name = "egret.txt";
	f = $fopen(name, "w");
end
always @(posedge clk) begin
	n <= n + 1;
	r <= {r[30:0], r[31] ^ r[21] ^ r[1] ^ r[0]};
	reset <= n < 20 || (n > 9000000 && n < 9000100);
	// the saved image, late as from the card, then every byte read back in turn
	ld <= n >= 3000 && n < 3256; la <= n[7:0] - 8'd184; ldat <= r[7:0]; sa <= n[12:5];
	if(n == 4000) rdy <= 1;
	if(rel == 0 || n < 9000200) begin tip <= 0; back <= 0; cb2 <= 1; end        // idle until the 68k runs, as on the board
	else begin
	if(n[10:0] == 0) tip  <= r[3] | r[9];
	if(n[8:0] == 0)  back <= r[4];
	if(n[6:0] == 0)  cb2  <= r[5];
	if(n[9:0] == 0)  line <= r[6] | r[7];
	end
	if(cen) begin
		c <= c + 1; lr <= r68; if(lr && !r68) rel <= rel + 1; lpb <= pb; if(pb != lpb) moves <= moves + 1;
		$fwrite(f, "%b%b%b%b%b%b%b%b%b%b%b%b%b%b %h%h%h%h%h\n", treq, byteack, cb1, cb2o, cb2oe, irq, adbo, r68, nmi, wstb, ptd,
			hsd, dtr, run, pb, pboe, sd, dpb, dpc);
	end
	// the whole RAM, the copied PRAM in it, 60 times
	if(n[17:0] == 5) begin for(int i = 0; i < 368; i = i + 1) $fwrite(f, "%h", u.intram[i]); $fwrite(f, " RAM\n"); end
	if(n == 16000000) begin $display("egret: %0d enables, port B moved %0d times, the 68k released %0d times", c, moves, rel); $fclose(f); $finish; end
end
endmodule
