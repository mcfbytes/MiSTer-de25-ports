// SPDX-License-Identifier: GPL-3.0-or-later
// ieeedrv_step.sv with ieeedrv_track.sv, an 8250, unsaved data on the track each time (tb/de25/pet_bench.sh side):
// a side change, then the other unit and side in one write to the port: the old track is saved before the new one is loaded.
// Then the controller ROM's 20 us dip of the head line before a job on the same side: nothing is loaded or saved.
// Last, that dip with the timer interrupt in it, 200 us with the other unit selected for a while: saved first, then two loads.
`timescale 1ns/1ps
module pet_side_tb;
bit clk = 0; always #5 clk = ~clk;
logic reset = 1, ce = 0, hd = 0, we = 0, sel = 0; logic [1:0] ack = 0;
wire [1:0] save, chg, rd, wr, busy; wire act, dchg; wire [7:0] track [2], ltrack; wire [31:0] lba [2]; wire [5:0] cnt [2];
string log = "";
always @(posedge clk) ce <= $urandom % 7 < 2;
for (genvar i = 0; i < 2; i++) begin : g
	ieeedrv_step s (.clk_sys(clk), .reset, .ce, .drv_type(1'b0), .mounted(1'b0), .selected(sel == i), .active(act == i),
		.changing(dchg), .mtr(1'b1), .stp(2'b00), .we(we && sel == i), .rw(1'b1), .hd, .save_track(save[i]), .track(track[i]), .track_changing(chg[i]));
end
ieeedrv_track t (.clk_sys(clk), .reset, .ce, .halt(1'b0), .drv_type(1'b0), .mounted(2'b00), .drv_mtr(2'b11), .drv_sel(sel),
	.drv_hd(hd), .drv_act(act), .drv_changing(dchg), .sd_lba(lba), .sd_blk_cnt(cnt), .sd_rd(rd), .sd_wr(wr), .sd_ack(ack),
	.save_track(save), .track, .ltrack, .busy);
// the host looks after the reset: sd_rd stands for a few clocks before it, as with upstream's text
initial begin wait (!reset); forever begin
	@(posedge clk);
	for (int i = 0; i < 2; i++) if (rd[i] || wr[i]) begin
		log = {log, $sformatf("%s%0d:%0d ", wr[i] ? "W" : "R", i, lba[i])};
		repeat (30) @(posedge clk); ack[i] <= 1; repeat (3000) @(posedge clk); ack[i] <= 0; repeat (5) @(posedge clk);
	end
end end
task automatic wrote(); we <= 1; @(posedge clk); we <= 0; repeat (100) @(posedge clk); endtask
initial begin
	repeat (100) @(posedge clk); reset <= 0; repeat (10000) @(posedge clk);
	wrote(); hd <= 1; repeat (700000) @(posedge clk);             // track 39 (LBA 1102) to track 116 (3185)
	wrote(); hd <= 0; sel <= 1; repeat (700000) @(posedge clk);   // the other unit and the other side in one write
	hd <= 1; repeat (700000) @(posedge clk);                      // unit 1 to track 116
	wrote(); hd <= 0; repeat (1100) @(posedge clk); hd <= 1; repeat (700000) @(posedge clk);
	wrote(); hd <= 0; repeat (6500) @(posedge clk); sel <= 0; repeat (3000) @(posedge clk);
	sel <= 1; repeat (1800) @(posedge clk); hd <= 1; repeat (700000) @(posedge clk);
	$display("%s pet_side: %s", log == "R0:1102 W0:1102 R0:3185 W0:3185 R1:1102 R1:3185 W1:3185 R1:1102 R1:3185 " ? "PASS" : "FAIL", log);
	$finish;
end
endmodule
