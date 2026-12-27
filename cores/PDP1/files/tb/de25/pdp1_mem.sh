#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/pdp1_mem_a5.sv against src/memory.v on models of its Cyclone V blocks (pdp1_models.sv), module by module, every
# clock (pdp1_mem_tb.sv). Four planted faults (each delay one short, no bypass, 16 divider stages) must each be found.
# usage: tb/de25/pdp1_mem.sh   (needs Verilator 5; about a minute)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
. "$(dirname "$0")/pdp1_lib.sh"
one() { build "$1" pdp1_mem_tb -DPDP1_M10K tb/de25/pdp1_models.sv tb/de25/pdp1_mem_tb.sv "$O/memory_m10.v" de25/rtl/ram_a5.sv "$2"; "$O/$1.obj/tb" > "$O/$1.log" 2>&1 || true; }
one a5 de25/rtl/pdp1_mem_a5.sv
cat "$O/a5.log"
grep -q '^pdp1_mem_tb: 0 failures' "$O/a5.log" || bad "the DE25 memories differ"
plant() { # NAME SED MODULE
	sed "$2" de25/rtl/pdp1_mem_a5.sv > "$O/$1.sv"
	! cmp -s "$O/$1.sv" de25/rtl/pdp1_mem_a5.sv || { bad "fault $1 changes nothing"; return; }
	one "$1" "$O/$1.sv"
	grep -q "^FAIL $3" "$O/$1.log" && echo "fault $1: found" || bad "fault $1 was not found"
}
plant line "s/ptr - 11'd1683/ptr - 11'd1682/" line
plant ring "s/ptr + 10'd2;/ptr + 10'd3;/" ring
plant bypass 's/fwd ? fwd_d : ram_q/ram_q/' main
plant divide 's/st\[STAGES\]\[33:0\]/st[STAGES-1][33:0]/' div
finish
