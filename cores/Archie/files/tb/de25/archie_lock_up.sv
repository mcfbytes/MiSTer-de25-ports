// SPDX-License-Identifier: GPL-3.0-or-later
// Models of Altera's RAMs for upstream's text in tb/de25/archie_lock.sh. Where the Cyclone V gives no defined value (a masked
// lane during a write) the model gives the old value inverted, so that a use of it shows.
module altsyncram #(parameter numwords_a = 1, widthad_a = 1, width_a = 1, width_byteena_a = 1, byte_size = 8, clock_enable_input_a = "",
	clock_enable_output_a = "", intended_device_family = "", lpm_hint = "", lpm_type = "", operation_mode = "", outdata_aclr_a = "",
	outdata_reg_a = "", power_up_uninitialized = "", read_during_write_mode_port_a = "")
(input [widthad_a-1:0] address_a, input clock0, input [width_a-1:0] data_a, input wren_a, output reg [width_a-1:0] q_a,
	input aclr0, aclr1, address_b, addressstall_a, addressstall_b, input [width_byteena_a-1:0] byteena_a, input byteena_b,
	clock1, clocken0, clocken1, clocken2, clocken3, data_b, output eccstatus, q_b, input rden_a, rden_b, wren_b);
reg [width_a-1:0] mem [0:numwords_a-1]; reg [width_a-1:0] q;
localparam L = width_a / width_byteena_a;
initial for (int i = 0; i < numwords_a; i++) mem[i] = 0;
always @(posedge clock0) begin
	q_a <= q;
	for (int i = 0; i < width_byteena_a; i++) begin
		if (wren_a && byteena_a[i]) begin mem[address_a][i*L +: L] <= data_a[i*L +: L]; q[i*L +: L] <= data_a[i*L +: L]; end
		else q[i*L +: L] <= mem[address_a][i*L +: L] ^ {L{wren_a}};
	end
end
endmodule
module dpram #(parameter AW = 8, DW = 8)
(input clock, input [AW-1:0] address_a, input [DW-1:0] data_a, input wren_a, output reg [DW-1:0] q_a,
	input [AW-1:0] address_b, input [DW-1:0] data_b, input wren_b, output reg [DW-1:0] q_b);
reg [DW-1:0] mem [0:(1<<AW)-1];
initial for (int i = 0; i < 1 << AW; i++) mem[i] = 0;
always @(posedge clock) begin
	if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end else q_a <= mem[address_a];
	if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end else q_b <= mem[address_b];
end
endmodule
