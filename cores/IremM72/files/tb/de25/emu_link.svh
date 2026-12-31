// SPDX-License-Identifier: GPL-3.0-or-later
// The HPS's side of an emu bench: the download player's frames (sys/hps_ocram_rx.sv) and the status and pad words straight on the bus.
// Included in a module that has `clk` (clk_sys), `bus` (HPS_BUS), `fail` and the macro GAP.
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0, fp_en = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 90000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] file [0:65535];
// a download of size bytes from file; wide: two bytes a word (hps_io's WIDE)
task automatic load(input [15:0] ix, input int size, input wide); int n, w;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += wide ? 2 * n : n) begin
		w = wide ? (size - p + 1) / 2 : size - p;
		n = w > 256 ? 256 : w;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = wide ? {file[p+2*i+1], file[p+2*i]} : {8'd0, file[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic words(input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < n; i++) begin io_d <= fw[i]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic status(input [127:0] v); fw[0] = 16'h1e; for (int i = 0; i < 8; i++) fw[i+1] = v[16*i +: 16]; words(9); endtask
task automatic pad(input int which, input [31:0] v); fw[0] = 16'h02 + which; fw[1] = v[15:0]; fw[2] = v[31:16]; words(3); endtask
task automatic fp(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk); repeat (2) @(posedge clk); endtask
reg [15:0] got [0:4095];
task automatic save(input [15:0] ix, input int n);                                       // an upload of n words into got
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); fp(16'h55); fp(ix); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h00AA); fp_en <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h54);
	for (int i = 0; i < n; i++) begin fp(16'h0); got[i] = bus[15:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h0000); fp_en <= 0; repeat (6) @(posedge clk);
endtask
