#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The declarations moved under MISTER_DE25 (de25/NOTES.md, "Other edits") must change nothing: every module of the core whose
# text the macro changes is elaborated from both texts, and yosys proves the two netlists equal, register by register.
# Not here, because their texts differ on purpose: mcode and sdram_cache (iigs_bench.sh), sdram_burst (iigs_sdram.sh), uthernet2 (iigs_uth.sh)
# and emu (iigs_moves.py compares its declarations and assignments as text). bram is a black box with the same pins.
# usage: tb/de25/iigs_moves.sh [F]   F: only planted faults, each of which must stay unproven; needs yosys with slang
#        env: DE25_TB_OUT (default tb/out/de25), ONLY (a module's name), FAULT ("file~text~new text")
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/iigs_moves
if [ "${1:-}" = F ]; then
	bad=0; mkdir -p "$O.F"; n=0
	while IFS='^' read -r m s; do
		n=$((n + 1)); l=$O.F/$n
		FAULT=$s ONLY=$m DE25_TB_OUT=$O.F/out$n sh tb/de25/iigs_moves.sh > "$l" 2>&1 < /dev/null &
	done <<'EOS'
hdd^rtl/hdd.v~assign sp_u        = sp_unit[1:0] - 2'd1;~assign sp_u        = sp_unit[1:0];
iwm_woz^rtl/iwm_woz.v~flux_write_mode   && !sp_mode_gate~flux_write_mode
scc^rtl/scc8530.v~reg [23:0] baud_divid_speed_a = 24'd1492;~reg [22:0] baud_divid_speed_a = 23'd1492;
vgc^rtl/vgc.v~reg [3:0] graphics_color;~reg [2:0] graphics_color;
woz_floppy_controller^rtl/woz_floppy_controller.sv~reg [31:0] flux_total_ticks_side1;~reg [30:0] flux_total_ticks_side1;
iigs^rtl/iigs.sv~assign sw2   = joystick_0[6]~assign sw2   = joystick_0[7]
emu^Apple-IIgs.sv~wire [15:0] WOZ_TRACK3_BIT_WR_ADDR;~wire [14:0] WOZ_TRACK3_BIT_WR_ADDR;
EOS
	wait
	for l in "$O.F"/[0-9]; do
		if r=$(grep '^FAIL .*\(Unproven\|differ\)' "$l"); then printf 'ok   fault: %.200s\n' "$r"; else echo "FAIL fault $l not named"; tail -3 "$l"; bad=1; fi
	done
	[ $bad = 0 ] && echo "iigs_moves F: PASS" || { echo "iigs_moves F: FAIL"; exit 1; }
	exit 0
fi
rm -rf "$O"; mkdir -p "$O"
exec python3 -B -I tb/de25/iigs_moves.py "$O" "${ONLY:-}"
