#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv, as the DE25-Nano builds it, against a strict model of the board's chips; then five broken copies of it,
# each of which must fail. Needs iverilog.
set -eu
cd "$(dirname "$0")/../.."
w=${TMPDIR:-/tmp}/gba_sdram.$$; mkdir -p "$w"; trap 'rm -rf "$w"' EXIT
rc=0

run() { # file, plusargs...
	iverilog -g2012 -DMISTER_DE25 -s tb -o "$w/a.out" tb/de25/gba_sdram_tb.sv "$1" 2>"$w/err" || { cat "$w/err"; return 1; }
	shift
	vvp -n "$w/a.out" "$@"
}

for m in "" +back; do run rtl/sdram.sv $m | tee "$w/log"; grep -q '^PASS$' "$w/log" || rc=1; done

fault() { # name, sed expression
	sed -E "$2" rtl/sdram.sv > "$w/f.sv"
	cmp -s rtl/sdram.sv "$w/f.sv" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.sv" +back > "$w/log" || true
	if grep -q '^FAIL$' "$w/log"; then echo "fault $1: caught"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "no wait after a write"      's/^(\t+state +)<= STATE_IDLE_3;/\1<= STATE_IDLE_2;/'
fault "short refresh"              's/STATE_IDLE_8;/STATE_IDLE_5;/'
fault "refresh in a precharge"     's/state    <= STATE_RFSH0;/begin state <= STATE_RFSH; command <= CMD_AUTO_REFRESH; chip <= 0; end/'
fault "one clock from ACTIVE"      's/state      <= STATE_WAIT;/state <= STATE_RW1;/'
fault "start-up refreshes 8 apart" 's/startup_refresh_max-58 \|\| refresh_count == startup_refresh_max-26/startup_refresh_max-55 || refresh_count == startup_refresh_max-23/'
[ $rc = 0 ] && echo "gba_sdram: pass" || echo "gba_sdram: FAIL"
exit $rc
