// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/controls/snk68_reset.sv with an enable in the place of a made clock: asserted at once, released at the second enable.
`default_nettype none
module snk_reset_ce(input wire clk, ce, async_reset, output wire sync_reset);
	(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
	(* preserve, dont_merge, dont_retime *) reg [1:0] release_pipe = 2'b11;
	always @(posedge clk or posedge async_reset)
		if (async_reset) release_pipe <= 2'b11;
		else if (ce) release_pipe <= {release_pipe[0], 1'b0};
	assign sync_reset = release_pipe[1];
endmodule
`default_nettype wire
