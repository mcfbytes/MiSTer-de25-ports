// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for the PET2001 benches (tb/de25/pet_bench.sh): the device's RAM, the PLL, a DDR slave, and hps_io with a
// disk server at the speed of the serial link or any other.
`timescale 1ns/1ps

// one write port, one read port; like the device it promises nothing when both meet at one address (~data here)
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a,
	input wire wren_a, output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
initial begin
	for (int i = 0; i < numwords_a; i++) mem[i] = 0;
	if (init_file != "") $readmemh(init_file, mem);
end
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? ~data_a : mem[address_a]; end
always @(posedge clock1) q_b <= (wren_a && address_a == address_b) ? ~data_a : mem[address_b];
endmodule

module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked = ~rst;
endmodule

// a DDR port with random BUSY and a read latency of MINLAT to MAXLAT clocks. Data may come while BUSY is high
module pet_ddr #(parameter MINLAT = 5, MAXLAT = 200, BUSYPCT = 40) (
	input clk, output logic busy = 1, input [7:0] burstcnt, input [28:0] addr, output logic [63:0] dout,
	output logic dout_ready = 0, input rd, input [63:0] din, input [7:0] be, input we);
logic [63:0] mem [4096];
int wait_n = 0, bad = 0; logic [11:0] ra;
always @(posedge clk) begin
	busy <= ($urandom % 100) < BUSYPCT;
	dout_ready <= 0;
	dout <= {$urandom, $urandom};
	if (!busy && we) for (int i = 0; i < 8; i++) if (be[i]) mem[addr[11:0]][i*8 +: 8] <= din[i*8 +: 8];
	if (!busy && rd) begin ra <= addr[11:0]; wait_n <= MINLAT + $urandom % (MAXLAT - MINLAT + 1); end
	if (!busy && (rd || we) && (addr[28:25] != 4'b0011 || burstcnt != 1 || wait_n != 0)) bad <= bad + 1;
	if (wait_n == 1) begin dout <= mem[ra]; dout_ready <= 1; end
	if (wait_n != 0) wait_n <= wait_n - 1;
end
endmodule

// the parts of hps_io that PET2001.sv uses. One image, in slot 0; the other slots answer with an empty block, as Main does.
// plusargs: IMG (a file), D4040 (drive 8 is a 4040), BYTE (clocks a byte; 157 is 2.8 us at 56 MHz), LAT (clocks to the ack)
module hps_io #(parameter CONF_STR = "", VDNUM = 1, BLKSZ = 2) (
	input clk_sys, inout [383:0] HPS_BUS, output logic [1:0] buttons, output logic [31:0] status, input [15:0] status_menumask,
	output logic forced_scandoubler, input [31:0] sd_lba [VDNUM], input [5:0] sd_blk_cnt [VDNUM],
	input [VDNUM-1:0] sd_rd, sd_wr, output logic [VDNUM-1:0] sd_ack, output logic [12:0] sd_buff_addr,
	output logic [7:0] sd_buff_dout, input [7:0] sd_buff_din [VDNUM], output logic sd_buff_wr,
	output logic [VDNUM-1:0] img_mounted, output logic [31:0] img_size, output logic img_readonly, output logic [10:0] ps2_key,
	output logic ioctl_download, output logic [7:0] ioctl_index, output logic ioctl_wr, output logic [24:0] ioctl_addr,
	output logic [7:0] ioctl_dout, input ioctl_wait);
byte unsigned disk [1100000];
int size, byte_clk = 157, lat = 2000, reads = 0, writes = 0, fd, n, a;
string img;
initial begin
	{buttons, status, forced_scandoubler, sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr, img_mounted, img_size, img_readonly} = '0;
	{ps2_key, ioctl_download, ioctl_index, ioctl_wr, ioctl_addr, ioctl_dout} = '0;
	if ($test$plusargs("D4040")) status[20] = 1;
	void'($value$plusargs("BYTE=%d", byte_clk));
	void'($value$plusargs("LAT=%d", lat));
	if (!$value$plusargs("IMG=%s", img)) begin $display("FAIL: no +IMG"); $finish; end
	fd = $fopen(img, "rb"); size = $fread(disk, fd); $fclose(fd);
	repeat (3000) @(posedge clk_sys);
	img_size <= size; img_mounted[0] <= 1;
	repeat (200) @(posedge clk_sys);
	img_mounted[0] <= 0;
	forever begin
		@(posedge clk_sys);
		for (int s = 0; s < VDNUM; s++) if (sd_rd[s] || sd_wr[s]) begin
			automatic bit w = !sd_rd[s];
			automatic int lba = sd_lba[s];
			repeat (lat) @(posedge clk_sys);
			n = (sd_blk_cnt[s] + 1) * 256;
			sd_ack[s] <= 1;
			for (a = 0; a < n; a++) begin
				sd_buff_addr <= 13'(a);
				repeat (byte_clk) @(posedge clk_sys);
				if (w) begin if (s == 0 && lba*256 + a < size) disk[lba*256 + a] = sd_buff_din[s]; end
				else begin
					sd_buff_dout <= (s == 0 && lba*256 + a < size) ? disk[lba*256 + a] : 8'd0;
					sd_buff_wr <= 1; @(posedge clk_sys); sd_buff_wr <= 0; @(posedge clk_sys);
				end
			end
			sd_ack[s] <= 0;
			if (w) writes++; else reads++;
			repeat (20) @(posedge clk_sys);
		end
	end
end
endmodule
