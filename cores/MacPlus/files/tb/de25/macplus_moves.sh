#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The declarations moved under MISTER_DE25 (de25/NOTES.md, "Quartus Prime Pro") must change nothing: every module of the core's
# sources is elaborated from both texts, with and without the macro, and yosys proves the two netlists equal, state by state.
# Left out by name, because their texts differ on purpose: rtc (mac_rtc.sh), se30_flp_encoder and
# fdhd_cell_drive (mac_fdhd.sh), scsi_dpram and cd_sdp (the same ports and answers in the framework's or the chip's RAM form).
# usage: tb/de25/macplus_moves.sh [F]   F: only planted faults, each of which must stay unproven; needs yosys with slang
#        env: DE25_TB_OUT (default tb/out/de25), ONLY (a module's name), FAULT ("file|text|new text")
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	bad=0
	while IFS='~' read -r m s; do
		FAULT=$s ONLY=$m sh tb/de25/macplus_moves.sh > "${TMPDIR:-/tmp}/macplus_moves.$$" 2>&1 || true
		if r=$(grep "^FAIL $m:.*Unproven" "${TMPDIR:-/tmp}/macplus_moves.$$"); then printf 'ok   %s: %s: %.120s\n' "$m" "${s#*|}" "$r"
		else echo "FAIL $m: not named"; tail -3 "${TMPDIR:-/tmp}/macplus_moves.$$"; bad=1; fi
		rm -f "${TMPDIR:-/tmp}/macplus_moves.$$"
	done <<'EOF'
scsi~rtl/scsi.v|reg [15:0] tlen;|reg [14:0] tlen;
ps2_kbd~rtl/ps2_kbd.sv|assign tick_long = pacetimer == 20'hfffff;|assign tick_long = pacetimer == 20'hffffe;
adb~rtl/adb.sv|reg  [15:0] kbdReg3;|reg  [14:0] kbdReg3;
scsi~rtl/scsi.v|assign cmd_read10 = (op_code == 8'h28);|assign cmd_read10 = (op_code == 8'h29);
dataController_top~rtl/dataController_top.sv|resetDelay != 0|resetDelay > 1
EOF
	[ $bad = 0 ] && echo "macplus_moves F: PASS" || { echo "macplus_moves F: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/macplus_moves
rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
exec python3 -B -I tb/de25/macplus_moves.py "$O" "${ONLY:-}"
