#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The floppy controller with a disk image of more than 512 KB, and commands during its mount scan (oric_edsk_tb.sv), 3 planted faults.
# usage: tb/de25/oric_edsk.sh   env: tb/de25/oric_iv.sh. Three scans of about 13 million clocks a run: minutes, not seconds.
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/oric_iv.sh
R="de25/rtl/ram_a5.sv de25/rtl/wd1793_dpram_a5.sv"
( iv main oric_edsk_tb tb/de25/oric_edsk_tb.sv rtl/wd1793.sv $R || touch "$out/bad"; tail -6 "$out/main.log" > "$out/main.res" ) &
n=0
while IFS='|' read -r name expr; do
	n=$((n + 1)); tr -d '\r' < rtl/wd1793.sv | sed "$expr" > "$out/f$n.sv"
	tr -d '\r' < rtl/wd1793.sv | cmp -s - "$out/f$n.sv" && { echo "FAIL fault $name: the edit matched nothing"; touch "$out/bad"; }
	( fault "$name" "f$n" oric_edsk_tb tb/de25/oric_edsk_tb.sv "$out/f$n.sv" $R > "$out/f$n.res" || touch "$out/bad" ) &
done <<'F'
upstream_buffer_address|s/{2'b00, scan_addr\[8:0\]}/{1'b0, scan_addr[9:0]}/
upstream_table_size|s/edsk\[4096\]/edsk[1992]/
command_in_the_scan|s/end else if(!(RWMODE & scan_active)) begin/end else begin/
F
wait; cat "$out"/main.res "$out"/f?.res
[ "$(cat "$out"/f?.res | wc -l)" = 3 ] && [ ! -e "$out/bad" ] && echo "PASSED: oric_edsk" || { echo "FAILED: oric_edsk"; exit 1; }
