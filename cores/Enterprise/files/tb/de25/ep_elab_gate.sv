// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ep_elab.sh, for yosys alone: boxes for the clock gate and the vendor's RAM (Verilator reads the bench's models)
(* blackbox *) module de25_clkgate(input wire inclk, input wire ena, output wire outclk);
endmodule
