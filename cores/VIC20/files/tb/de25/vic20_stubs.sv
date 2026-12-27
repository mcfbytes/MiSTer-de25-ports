// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for the IP tb/de25/vic20_top.sh has no source for: the two IOPLLs (de25/core_mhz, de25/vid_mhz) and the
// clock selector (de25/ip_core/core_clkmux.ip), and the RAM of de25/rtl/ram_a5.sv as a black box. For elaboration alone; tb/de25/vic20_clksw_tb.sv has timed ones.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk & ~rst}};
assign locked = ~rst;
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_0, outclk_1, outclk_2} = {3{refclk & ~rst}};
assign locked = ~rst;
endmodule

module core_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule

(* blackbox *)
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1, numwords_b = 2,
	address_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "", outdata_aclr_b = "", clock_enable_input_a = "",
	clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "", read_during_write_mode_port_a = "",
	read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
(
	input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b
);
endmodule
