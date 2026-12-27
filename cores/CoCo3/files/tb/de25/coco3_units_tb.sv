// SPDX-License-Identifier: GPL-3.0-or-later
// Upstream's text beside this port's for the parts whose structure differs (tb/de25/coco3_units.sh cuts them out)
`timescale 1ns/1ps
module coco3_units_tb;
integer bad = 0, n_nmi = 0, n_halt = 0, n_vdac = 0, n_line = 0, n_tape = 0, seed = 1, i;
task automatic cmp(input ok, input string s); if (!ok) begin
	bad = bad + 1; if (bad < 12) $display("differs: %s at %0t", s, $realtime);
end endtask
function integer rnd(input integer m); rnd = $unsigned($random(seed)) % m; endfunction

reg done = 0;                                         // the RAMs are filled
reg clk114 = 0; always #4 clk114 = ~clk114;
reg clk = 0; always @(posedge clk114) clk = ~clk;

// ---- the NMI latch, compared after each falling edge has settled
reg E = 0, nNMI = 1, nRESET = 0, clr = 0; reg [15:0] s_nxt = 0;
wire qn, qo;
nmi_new nn(clk, E, nNMI, nRESET, clr, s_nxt, qn);
nmi_old no(clk, E, nNMI, nRESET, clr, s_nxt, qo);
always @(posedge clk) begin
	#1;
	E = rnd(4) == 0; nNMI = rnd(6) != 0; clr = rnd(5) == 0; nRESET = rnd(200) != 0;
	if (rnd(3) == 0) s_nxt = rnd(3);
end
always @(negedge clk) begin #2; n_nmi = n_nmi + 1; cmp(qn === qo, "NMI latch"); end

// ---- the halt bit; INTRQ and the write change after the same edge, as in the core
reg rn = 0, ena = 0, always_ = 0, irq = 0; reg [7:0] din = 0;
wire hfn, hfo, hsn, hso;
fdc_new fn(clk, rn, ena, always_, irq, din, hfn); fdc_old fo(clk, rn, ena, always_, irq, din, hfo);
sdc_new sn(clk, rn, ena, always_, irq, din, hsn); sdc_old so(clk, rn, ena, always_, irq, din, hso);
always @(negedge clk) begin
	rn <= rnd(300) != 0; ena <= rnd(3) == 0; irq <= rnd(5) == 0; always_ <= rnd(4) == 0; din <= $random(seed);
	#2; n_halt = n_halt + 1; cmp(hfn === hfo, "fdc halt bit"); cmp(hsn === hso, "sdc_top halt bit");
end

// ---- the VDAC table on the pixel clock (Mister_Video.v's divider) and on clk with its enable
reg [1:0] div = 0; reg pix = 0; wire ce = div == 2'd1;
// one assignment: upstream's 0 and then 1 make a second edge in a simulator, which no register has
always @(posedge clk) begin div <= div + 1'b1; pix <= div == 2'd1 || div == 2'd2; end
reg [7:0] color = 0; reg pd = 0;
reg wren = 0; reg [7:0] wa = 0; reg [15:0] wd = 0;
always @(negedge clk) begin
	pd <= pix; if (!pix && pd) color <= rnd(256);
	wren <= rnd(40) == 0; wa <= rnd(256); wd <= $random(seed);
end
reg [15:0] vmem [0:255], vq; reg [7:0] va;
initial $readmemh(`VDAC_HEX, vmem);
always @(posedge clk) if (wren) vmem[wa] <= wd;
always @(posedge pix) begin va <= color; vq <= vmem[va]; end
wire [15:0] vn;
coco_vdac_a5 vdac(.clk(clk), .ce(ce), .rdaddress(color), .q(vn), .data(wd), .wraddress(wa), .wren(wren));
integer warm = 0, quiet = 0;
always @(negedge clk) begin
	warm = warm + 1; quiet = wren ? 0 : quiet + 1;    // a word changed while it is on its way may come out either way
	if (warm > 20 && quiet > 8) begin n_vdac = n_vdac + 1; cmp(vn === vq, "VDAC"); end
end

// ---- the line buffer: the address moves on clk's falling edge, the reader is on the next one
reg [15:0] lmem [0:511]; reg lwe = 0; reg [8:0] la = 0, lr = 0; reg [15:0] ld = 0; wire [15:0] lq;
always @(posedge clk114) begin
	if (lwe) lmem[la] <= ld;
	lwe <= rnd(2) == 0; la <= {1'b0, 8'(rnd(256))}; ld <= $random(seed);
end
always @(negedge clk) lr <= {1'b1, 8'(rnd(256))};     // never the half being written: the core reads what is complete
COCO_VID_RAM_BUF lb(.CLK(clk114), .CLK_R(clk), .ADDR_I(la), .ADDR_O(lr), .WE(lwe), .DATA_I(ld), .DATA_O(lq));
always @(negedge clk) if (done) begin n_line = n_line + 1; cmp(lq === lmem[lr], "line buffer"); end

// ---- the cassette RAM: address and reader on clk's rising edge
reg [7:0] tmem [0:65535]; reg trw = 1; reg [15:0] ta = 0; reg [7:0] td = 0; wire [7:0] tq; reg tw_d = 0;
always @(posedge clk) begin
	if (!trw) tmem[ta] <= td;
	tw_d <= ~trw;
	if (trw && !tw_d && done) begin n_tape = n_tape + 1; cmp(tq === tmem[ta], "cassette RAM"); end
	if (done) begin trw <= rnd(4) != 0; ta <= rnd(1024); td <= $random(seed); end
end
COCO_SRAM tr(.CLK(clk), .ADDR(ta), .R_W(trw), .DATA_I(td), .DATA_O(tq));

initial begin
	// both copies start with the same contents
	for (i = 0; i < 512; i = i + 1) begin lmem[i] = i * 37; lb.ram.plain.ram.mem[i] = i * 37; end
	for (i = 0; i < 65536; i = i + 1) begin tmem[i] = i * 5; tr.ram.plain.ram.mem[i] = i * 5; end
	repeat (4) @(negedge clk); done = 1;
	repeat (200000) @(posedge clk);
	if (bad == 0 && n_nmi > 1000 && n_halt > 1000 && n_vdac > 1000 && n_line > 1000 && n_tape > 1000)
		$display("PASS %0d NMI, %0d halt, %0d VDAC, %0d line buffer and %0d tape comparisons", n_nmi, n_halt, n_vdac, n_line, n_tape);
	else $display("FAIL %0d differences of %0d %0d %0d %0d %0d", bad, n_nmi, n_halt, n_vdac, n_line, n_tape);
	$finish;
end
endmodule

module altera_syncram #(parameter operation_mode = "", parameter integer width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1,
	widthad_b = 1, numwords_b = 2, parameter address_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "",
	outdata_aclr_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
initial if (init_file == "rtl/VDAC.mif") $readmemh(`VDAC_HEX, mem);
always @(posedge clock0) if (wren_a) mem[address_a] <= data_a;
always @(posedge clock1) q_b <= mem[address_b];
endmodule
