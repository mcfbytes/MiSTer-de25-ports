// SPDX-License-Identifier: GPL-3.0-or-later
// The blitter's clock bundle, which rtl/stBlitter.sv declares outside any module and AtariST.sv uses too. Quartus
// Prime Pro compiles each file in a scope of its own, so here the type is in a package. The text is stBlitter.sv's.

package blt_pkg;

typedef struct {
	logic clk;
	logic aRESETn;		// Async neg reset on FPGA reset	
	logic sReset;		// Sync reset on emulated system
	logic extReset;		// Only external	
	logic pwrUp;		// Asserted together with sReset on coldstart
	
	logic enPhi1, enPhi2;	// Clock enables. Next cycle is PHI1 or PHI2
	logic anyPhi;			// Next cycle is either PHI1 or PHI2. Might be always true if clock 2x
	logic phi1, phi2;		// In PHI1 or PHI2 phase
} blt_clks;

endpackage
