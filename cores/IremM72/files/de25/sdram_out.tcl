# SPDX-License-Identifier: GPL-3.0-or-later
# Read after de25_pins.tcl: the SDRAM's address, commands and data leave from registers in the fabric, not in the pads.
# The way to the pad is then the clock pin's own kind, and the fitter can lengthen it for the hold (de25/NOTES.md, "Phase").
set_instance_assignment -name FAST_OUTPUT_REGISTER OFF -to SDRAM_*
set_instance_assignment -name FAST_OUTPUT_ENABLE_REGISTER OFF -to SDRAM_DQ[*]
