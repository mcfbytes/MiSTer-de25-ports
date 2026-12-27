#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The floppy controller against upstream's text (oric_fdc_tb.sv): forward references, tables, one write port for the sector counts.
# usage: tb/de25/oric_fdc.sh   env: tb/de25/oric_iv.sh
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/oric_iv.sh
# Upstream reads two names outside the generate blocks that declare them, which Icarus refuses. So the reference is this file with
# its declarations at the top and upstream's tables, their writes and its sector buffer (oric_same.py holds that text to upstream's).
python3 -I - "$out/ref.sv" <<'EOP' || { echo "FAILED: oric_fdc, no reference"; exit 1; }
import re, sys
t = open('rtl/wd1793.sv', newline='').read().replace('\r\n', '\n')
i = t.index('generate\n\tif(EDSK) begin')
low = t[i:].replace('MISTER_DE25', 'NOT_THE_REFERENCE')
low, n = re.subn(r'`ifndef NOT_THE_REFERENCE\n\t\treg  \[7:0\] spt_addr;\n`endif\n', '', low); assert n == 1
t = re.sub(r'\bwd1793(_dpram)?\b', r'wd_ref\1', t[:i] + low); assert t.count('module wd_ref') == 2
open(sys.argv[1], 'w').write(t)
EOP
R="de25/rtl/ram_a5.sv de25/rtl/wd1793_dpram_a5.sv"
( iv main oric_fdc_tb tb/de25/oric_fdc_tb.sv "$out/ref.sv" rtl/wd1793.sv $R || touch "$out/bad"; tail -6 "$out/main.log" > "$out/main.res" ) &
n=0
while IFS='|' read -r name expr; do
	n=$((n + 1)); tr -d '\r' < rtl/wd1793.sv | sed "$expr" > "$out/f$n.sv"
	tr -d '\r' < rtl/wd1793.sv | cmp -s - "$out/f$n.sv" && { echo "FAIL fault $name: the edit matched nothing"; touch "$out/bad"; }
	( fault "$name" "f$n" oric_fdc_tb tb/de25/oric_fdc_tb.sv "$out/ref.sv" "$out/f$n.sv" $R > "$out/f$n.res" || touch "$out/bad" ) &
done <<'F'
counts_not_written|s/if(spt_we) spt/if(1'b0) spt/
side_ignored|s/spt_wa = (side ? (spt_size >> 1) : 8'd0) + track/spt_wa = track/
next_sector|s/>= edsk_size) ? 12'd0/>= edsk_size) ? 12'd1/
F
wait; cat "$out"/main.res "$out"/f?.res
[ "$(cat "$out"/f?.res | wc -l)" = 3 ] && [ ! -e "$out/bad" ] && echo "PASSED: oric_fdc" || { echo "FAILED: oric_fdc"; exit 1; }
