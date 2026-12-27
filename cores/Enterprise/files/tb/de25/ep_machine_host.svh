// SPDX-License-Identifier: GPL-3.0-or-later
// The body of tb/de25/ep_machine.sh's stand-in for hps_io, behind the real module's header
localparam DW = (WIDE) ? 15 : 7;
localparam AW = (WIDE) ? 12 : 13;
localparam VD = VDNUM-1;
reg [7:0] img0 [0:1048575]; reg [7:0] img1 [0:737279];
integer i, j, n = 0, nr0 = 0, nr1 = 0, nw = 0, sp = 2;
reg w; reg [31:0] lb; integer s;
assign buttons = 0; assign forced_scandoubler = 0;
initial begin
	void'($value$plusargs("SPEED=%d", sp));
	status = 0; status[8:7] = sp[1:0];
	joystick_0 = 32'h15; joystick_1 = 32'h2A; img_mounted = 0; img_size = 0; sd_ack = 0; sd_buff_wr = 0; sd_buff_addr = 0; sd_buff_dout = 0;
	for (i = 0; i < 1048576; i = i + 1) img0[i] = 8'(i * 7 + (i >> 9) * 29 + 3);
	for (i = 0; i < 737280; i = i + 1) img1[i] = 8'(i * 11 + (i >> 9) * 53 + 5);
end
task key(input [7:0] c, input m); begin ps2_key = {~ps2_key[10], m, 1'b0, c}; repeat (50) @(negedge clk_sys); end endtask
initial begin
	repeat (200) @(negedge clk_sys);
	img_size = 1048576; img_mounted = 1; repeat (8) @(negedge clk_sys); img_mounted = 0; repeat (100) @(negedge clk_sys);
	img_size = 737280; img_mounted = 2; repeat (8) @(negedge clk_sys); img_mounted = 0; repeat (100) @(negedge clk_sys);
	key(8'h1C, 1); key(8'h29, 1); key(8'h76, 1); key(8'h5A, 1); key(8'h43, 1); key(8'h3A, 1); key(8'h66, 1); key(8'h29, 0);
	forever begin
		@(negedge clk_sys);
		if (sd_rd != 0 || sd_wr != 0) begin
			s = (sd_rd[0] | sd_wr[0]) ? 0 : 1; w = sd_wr[s]; lb = sd_lba[s];
			repeat (300) @(negedge clk_sys); sd_ack[s] = 1; repeat (12) @(negedge clk_sys);
			for (j = 0; j < 512; j = j + 1) begin
				sd_buff_addr = 14'(j);
				if (!w) begin sd_buff_dout = s == 0 ? img0[20'(lb * 512 + j)] : img1[20'(lb * 512 + j)]; sd_buff_wr = 1; end
				@(negedge clk_sys); sd_buff_wr = 0; repeat (5) @(negedge clk_sys);
				if (w) begin if (s == 0) img0[20'(lb * 512 + j)] = sd_buff_din[0]; else img1[20'(lb * 512 + j)] = sd_buff_din[1]; end
			end
			if (w) nw = nw + 1; else if (s == 0) nr0 = nr0 + 1; else nr1 = nr1 + 1;
			$display("H %s slot %0d block %0d", w ? "write" : "read", s, lb);
			repeat (12) @(negedge clk_sys); sd_ack = 0; repeat (40) @(negedge clk_sys);
		end
	end
end
endmodule
