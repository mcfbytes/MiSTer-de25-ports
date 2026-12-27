#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Pravetz drive's track buffer with a slow host (oric_trk_tb.sv), and 3 planted faults: the first two are upstream's behaviour.
# usage: tb/de25/oric_trk.sh   env: tb/de25/oric_iv.sh
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/oric_iv.sh
S=rtl/apple2_disk/floppy_track.sv R="de25/rtl/ram_a5.sv de25/rtl/dpram_a5.sv"
fail=0
iv main oric_trk_tb tb/de25/oric_trk_tb.sv $S $R || fail=1; tail -6 "$out/main.log"
n=0
while IFS='|' read -r name expr; do
	n=$((n + 1)); sed "$expr" $S > "$out/f$n.sv"
	cmp -s $S "$out/f$n.sv" && { echo "FAIL fault $name: the edit matched nothing"; fail=1; }
	fault "$name" "f$n" oric_trk_tb tb/de25/oric_trk_tb.sv "$out/f$n.sv" $R || fail=1
done <<'F'
nibbles_while_loading|s/busy ? 8'h00 : track_do/track_do/
whole_track_first|s/(saving || cur_track == track)/1'b1/
save_cut_short|s/(saving || cur_track == track)/(cur_track == track)/
F
[ $fail = 0 ] && echo "PASSED: oric_trk" || { echo "FAILED: oric_trk"; exit 1; }
